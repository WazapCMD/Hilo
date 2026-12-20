import Foundation
import SQLite3

struct IncomingMessage: Equatable {
    let sender: String
    let preview: String
}

enum MessagesInbox {
    struct Scan {
        let checkpoint: Int64
        let latest: IncomingMessage?
    }

    private struct Unavailable: Error {}
    private static let appleEpoch: TimeInterval = 978_307_200

    static func scan(database: URL, after cursor: Int64?, now: Date = Date()) throws -> Scan {
        var connection: OpaquePointer?
        let status = sqlite3_open_v2(database.path, &connection, SQLITE_OPEN_READONLY, nil)
        defer { if let connection { sqlite3_close(connection) } }
        guard status == SQLITE_OK, let connection else { throw Unavailable() }
        sqlite3_busy_timeout(connection, 100)

        let top = try statement(connection, "SELECT coalesce(max(ROWID), 0) FROM message")
        defer { sqlite3_finalize(top) }
        guard sqlite3_step(top) == SQLITE_ROW else { throw Unavailable() }
        let checkpoint = sqlite3_column_int64(top, 0)
        guard let cursor, cursor < checkpoint else { return Scan(checkpoint: checkpoint, latest: nil) }

        let query = """
            SELECT coalesce(h.id, ''), substr(m.text, 1, 240),
                   CASE WHEN length(m.attributedBody) <= 131072 THEN m.attributedBody END
              FROM message m
              LEFT JOIN handle h ON h.ROWID = m.handle_id
             WHERE m.ROWID > ? AND m.ROWID <= ? AND m.is_from_me = 0 AND m.item_type = 0
               AND coalesce(m.associated_message_type, 0) = 0
               AND CASE WHEN m.date > 1000000000000 THEN m.date / 1000000000.0 ELSE m.date END >= ?
             ORDER BY m.ROWID DESC LIMIT 1
            """
        let row = try statement(connection, query)
        defer { sqlite3_finalize(row) }
        sqlite3_bind_int64(row, 1, cursor)
        sqlite3_bind_int64(row, 2, checkpoint)
        let minimumDate = now.timeIntervalSince1970 - appleEpoch - 90
        sqlite3_bind_double(row, 3, minimumDate)
        switch sqlite3_step(row) {
        case SQLITE_DONE:
            return Scan(checkpoint: checkpoint, latest: nil)
        case SQLITE_ROW:
            let sender = clean(columnText(row, 0) ?? "", limit: 90)
            let plain = clean(columnText(row, 1) ?? "", limit: 160)
            var preview = plain
            if preview.isEmpty, let bytes = sqlite3_column_blob(row, 2) {
                let body = Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, 2)))
                preview = clean(decodeAttributedBody(body) ?? "", limit: 160)
            }
            return Scan(checkpoint: checkpoint, latest: IncomingMessage(
                sender: sender.isEmpty ? "Messages" : sender,
                preview: preview.isEmpty ? "Nouveau message reçu" : preview
            ))
        default:
            throw Unavailable()
        }
    }

    private static func statement(_ db: OpaquePointer, _ sql: String) throws -> OpaquePointer {
        var result: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &result, nil) == SQLITE_OK, let result else {
            if let result { sqlite3_finalize(result) }
            throw Unavailable()
        }
        return result
    }

    private static func columnText(_ row: OpaquePointer, _ index: Int32) -> String? {
        sqlite3_column_text(row, index).map { String(cString: $0) }
    }

    private static func clean(_ text: String, limit: Int) -> String {
        let scalars = text.unicodeScalars.filter { scalar in
            !CharacterSet.controlCharacters.contains(scalar) || CharacterSet.newlines.contains(scalar)
        }
        let cleaned = String(String.UnicodeScalarView(scalars)).replacingOccurrences(of: "\u{FFFC}", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(cleaned.prefix(limit))
    }

    /// Extract only the first inline NSString. Other archive objects are ignored.
    static func decodeAttributedBody(_ data: Data) -> String? {
        let header = Data([4, 11]) + Data("streamtyped".utf8)
        guard data.starts(with: header),
              let name = data.prefix(512).range(of: Data("NSString".utf8)),
              let value = data.prefix(512).range(of: Data([0x84, 0x01, 0x2B]),
                                                  in: name.upperBound..<min(512, data.count)),
              value.upperBound < data.count else { return nil }

        var cursor = value.upperBound
        let prefix = data[cursor]
        cursor += 1
        var length: UInt64 = UInt64(prefix)
        if prefix >= 0x80 {
            let width: Int
            switch prefix {
            case 0x81: width = 2
            case 0x82: width = 4
            case 0x83: width = 8
            default: return nil
            }
            guard cursor + width <= data.count else { return nil }
            length = 0
            for index in 0..<width { length |= UInt64(data[cursor + index]) << (index * 8) }
            cursor += width
        }
        guard length <= UInt64(data.count - cursor) else { return nil }
        return String(data: data[cursor..<(cursor + Int(length))], encoding: .utf8)
    }
}

final class MessagesMonitor {
    private let queue = DispatchQueue(label: "fr.nael.ilot.messages", qos: .utility)
    private let database = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Messages/chat.db")
    private var cursor: Int64?
    private var running = false
    private var generation = 0

    func poll(deliver: @escaping (IncomingMessage?) -> Void, unavailable: @escaping () -> Void) {
        guard !running else { return }
        running = true
        let database = database
        let cursor = cursor
        let generation = generation
        queue.async { [weak self] in
            let result = try? MessagesInbox.scan(database: database, after: cursor)
            DispatchQueue.main.async {
                guard let self, self.generation == generation else { return }
                self.running = false
                guard let result else {
                    unavailable()
                    return
                }
                self.cursor = result.checkpoint
                deliver(result.latest)
            }
        }
    }

    func reset() {
        generation += 1
        running = false
        cursor = nil
    }
}
