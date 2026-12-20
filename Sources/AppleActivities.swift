import AppKit
import ApplicationServices
import SQLite3

struct AppleClockActivity: Equatable {
    let title: String
    let symbol: String
    let value: String
    let running: Bool

    var canReset = false

    enum StopwatchCommand {
        case stop, start, reset
    }

    var isStopwatch: Bool { symbol == "stopwatch" }

    static func read(pid: pid_t) -> Self? {
        windows(pid: pid).lazy.compactMap(readWindow).first
    }

    static func controlStopwatch(pid: pid_t, command: StopwatchCommand) -> Bool {
        for window in windows(pid: pid) {
            let elements = descendants(window, depth: 10)
            guard let toggle = elements.first(where: { identifier($0) == "StartStopButton" }),
                  let running = stopwatchRunning(toggle) else { continue }
            let target: AXUIElement?
            switch command {
            case .stop: target = running ? toggle : nil
            case .start: target = running ? nil : toggle
            case .reset: target = running ? nil : enabledResetButton(in: elements)
            }
            guard let target else { return false }
            return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
        }
        return false
    }

    private static func windows(pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.6)
        var windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        if let focused = attribute(app, kAXFocusedWindowAttribute), CFGetTypeID(focused) == AXUIElementGetTypeID() {
            windows.insert(focused as! AXUIElement, at: 0)
        }
        return windows
    }

    private static func readWindow(_ window: AXUIElement) -> Self? {
        let elements = descendants(window, depth: 10)
        if let button = elements.first(where: { identifier($0) == "StartStopButton" }),
           let running = stopwatchRunning(button) {
            let time = elements.first { identifier($0) == "stopwatch-time" }.flatMap(label)
            return Self(title: "Chronomètre Apple", symbol: "stopwatch",
                        value: time ?? (running ? "En cours" : "À l’arrêt"), running: running,
                        canReset: !running && enabledResetButton(in: elements) != nil)
        }
        let timers = elements.filter {
            let id = identifier($0)
            return id.hasPrefix("single-timer-") || id.hasPrefix("timer-cell-")
        }
        return timers.compactMap(readTimer).sorted { $0.running && !$1.running }.first
    }

    private static func stopwatchRunning(_ button: AXUIElement) -> Bool? {
        switch label(button)?.lowercased() {
        case "stop", "arrêter", "arrêt", "pause": true
        case "start", "démarrer", "reprendre", "resume": false
        default: nil
        }
    }

    private static func enabledResetButton(in elements: [AXUIElement]) -> AXUIElement? {
        elements.first {
            identifier($0) == "LapResetButton" && (attribute($0, kAXEnabledAttribute) as? Bool == true)
        }
    }

    private static func readTimer(_ timer: AXUIElement) -> Self? {
        let elements = descendants(timer, depth: 4)
        guard let button = elements.first(where: { identifier($0) == "PauseResumeButton" }),
              let action = label(button)?.lowercased(),
              ["pause", "reprendre", "resume"].contains(action),
              let value = elements.compactMap(label).first(where: isTimeValue) else { return nil }
        return Self(title: "Minuteur Apple", symbol: "timer", value: value, running: action == "pause")
    }

    // Clock's timer service persists active timers separately from its window.
    static func readStoredTimer(now: Date = Date()) -> Self? {
        let database = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.mobiletimerd/local.sqlite")
        var connection: OpaquePointer?
        let status = sqlite3_open_v2(database.path, &connection, SQLITE_OPEN_READONLY, nil)
        defer { if let connection { sqlite3_close(connection) } }
        guard status == SQLITE_OK, let connection else { return nil }

        let sql = """
            SELECT ZSTATE, ZFIRETIME, ZDURATION FROM ZMTCDTIMER
            WHERE ZSTATE IN (2, 3) AND ZFIRETIME IS NOT NULL
            ORDER BY ZSTATE DESC, Z_PK DESC LIMIT 32
            """
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(connection, sql, -1, &query, nil) == SQLITE_OK,
              let query else { return nil }
        defer { sqlite3_finalize(query) }

        var closest: TimeInterval?
        var paused: TimeInterval?
        while sqlite3_step(query) == SQLITE_ROW {
            let running = sqlite3_column_int(query, 0) == 3
            guard let bytes = sqlite3_column_blob(query, 1),
                  (1...4096).contains(sqlite3_column_bytes(query, 1)) else { continue }
            let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(query, 1)))
            guard let remaining = timerInterval(data, running: running, now: now),
                  remaining <= sqlite3_column_double(query, 2) + 2 else { continue }
            if running { closest = min(closest ?? remaining, remaining) }
            else if paused == nil { paused = remaining }
        }

        guard let remaining = closest ?? paused else { return nil }
        let seconds = Int(ceil(remaining))
        let value = seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
        return Self(title: "Minuteur Apple", symbol: "timer", value: value, running: closest != nil)
    }

    static func timerInterval(_ data: Data, running: Bool, now: Date) -> TimeInterval? {
        guard let archive = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let objects = archive["$objects"] as? [Any] else { return nil }
        let key = running ? "NS.time" : "MTTimerTimeInterval"
        let value = objects.compactMap { ($0 as? [String: Any])?[key] as? NSNumber }.first
        guard let value else { return nil }
        let remaining = value.doubleValue - (running ? now.timeIntervalSinceReferenceDate : 0)
        guard remaining.isFinite, (0...359_999).contains(remaining), remaining > 0 else { return nil }
        return remaining
    }

    static func isTimeValue(_ value: String) -> Bool {
        let fields = value.split(separator: ":", omittingEmptySubsequences: false)
        return (2...3).contains(fields.count) && fields.enumerated().allSatisfy { index, field in
            guard let number = Int(field), number >= 0 else { return false }
            return index == 0 || (field.count == 2 && number < 60)
        }
    }

    private static func descendants(_ element: AXUIElement, depth: Int) -> [AXUIElement] {
        guard depth > 0 else { return [] }
        let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
        return children.prefix(32).flatMap { [$0] + descendants($0, depth: depth - 1) }
    }

    private static func identifier(_ element: AXUIElement) -> String {
        attribute(element, kAXIdentifierAttribute) as? String ?? ""
    }

    private static func label(_ element: AXUIElement) -> String? {
        for key in [kAXDescriptionAttribute, kAXTitleAttribute, kAXValueAttribute] {
            if let text = attribute(element, key) as? String, !text.isEmpty { return text }
        }
        return nil
    }

    private static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success ? value : nil
    }
}
