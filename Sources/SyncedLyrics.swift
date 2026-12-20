import Foundation

struct LyricLine {
    let time: TimeInterval
    let text: String
}

enum SyncedLyrics {
    /// Index of the line being sung and how far through it we are (0…1), for the karaoke fill.
    static func karaoke(in lines: [LyricLine], at elapsed: Double) -> (index: Int, progress: Double)? {
        guard let index = lines.lastIndex(where: { $0.time <= elapsed + 0.15 }) else { return nil }
        let start = lines[index].time
        let end = index + 1 < lines.count ? lines[index + 1].time : start + 4
        // Words are sung in the first ~85 % of the gap; the rest is breathing room.
        let span = max(0.6, (end - start) * 0.85)
        return (index, min(1, max(0, (elapsed - start) / span)))
    }

    private struct Response: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let syncedLyrics: String?
    }

    private enum Lookup {
        case found(Data)
        case missing
    }

    /// nil denotes a temporary failure. An empty array denotes a track without a match.
    static func fetch(for track: Track) async -> [LyricLine]? {
        guard !track.title.isEmpty, !track.artist.isEmpty else { return [] }
        var signature = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album)
        ]
        if (1...3600).contains(track.duration) {
            signature.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded()))))
        }

        guard let exact = await response(path: "/api/get", query: signature) else { return nil }
        if case let .found(match) = exact, let record = try? JSONDecoder().decode(Response.self, from: match) {
            let lines = parse(record.syncedLyrics ?? "")
            if !lines.isEmpty { return lines }
        }
        guard !Task.isCancelled else { return nil }

        // Spotify sometimes prefixes titles with track numbers or album symbols.
        // Match artist, normalized title and duration before using search results.
        let search = [
            URLQueryItem(name: "track_name", value: withoutTrackPrefix(track.title)),
            URLQueryItem(name: "artist_name", value: track.artist)
        ]
        guard let result = await response(path: "/api/search", query: search) else { return nil }
        guard case let .found(data) = result, let records = try? JSONDecoder().decode([Response].self, from: data)
        else { return [] }
        let title = normalize(track.title)
        let artist = normalize(track.artist)
        let ranked = records.filter { record in
            guard let name = record.trackName, let performer = record.artistName, let duration = record.duration else {
                return false
            }
            return normalize(name) == title && normalize(performer) == artist &&
                abs(duration - track.duration) <= 4 && record.syncedLyrics?.isEmpty == false
        }.sorted { abs(($0.duration ?? 0) - track.duration) < abs(($1.duration ?? 0) - track.duration) }

        return parse(ranked.first?.syncedLyrics ?? "")
    }

    private static func response(path: String, query: [URLQueryItem]) async -> Lookup? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = query
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Hilo/1.1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, reply) = try await URLSession.shared.data(for: request)
            guard let http = reply as? HTTPURLResponse else { return nil }
            switch http.statusCode {
            case 200: return .found(data)
            case 404: return .missing
            default: return nil
            }
        } catch { return nil }
    }

    private static func withoutTrackPrefix(_ text: String) -> String {
        text.replacingOccurrences(of: #"^[[:alnum:]]{1,3}[.)]\s+"#, with: "", options: .regularExpression)
    }

    static func normalize(_ text: String) -> String {
        withoutTrackPrefix(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined()
    }

    static func parse(_ lrc: String) -> [LyricLine] {
        let offset = lrc.split(whereSeparator: \.isNewline).compactMap { line -> Double? in
            guard line.hasPrefix("[offset:"), line.hasSuffix("]") else { return nil }
            return Double(line.dropFirst(8).dropLast()).flatMap { $0.isFinite ? $0 / 1000 : nil }
        }.last ?? 0
        return lrc.split(whereSeparator: \.isNewline).flatMap { line -> [LyricLine] in
            var tail = line
            var times: [TimeInterval] = []
            while tail.first == "[", let end = tail.firstIndex(of: "]") {
                let stamp = tail[tail.index(after: tail.startIndex)..<end].split(separator: ":")
                guard stamp.count == 2, let minutes = Int(stamp[0]), let seconds = Double(stamp[1]),
                      minutes >= 0, (0..<60).contains(seconds) else { break }
                times.append(max(0, Double(minutes) * 60 + seconds + offset))
                tail = tail[tail.index(after: end)...]
            }
            let text = tail.trimmingCharacters(in: .whitespaces)
            return times.map { LyricLine(time: $0, text: text) }
        }.sorted { $0.time < $1.time }
    }
}
