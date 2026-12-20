import AppKit
import ServiceManagement

// MARK: - Launch at login

enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns an error message to show, or nil when the change worked.
    @discardableResult
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            if on, SMAppService.mainApp.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
                return "Autorise Hilo dans Réglages Système › Ouverture."
            }
            return "Impossible de modifier l’ouverture automatique (\(error.localizedDescription))."
        }
    }
}

// MARK: - Listening statistics (kept on this Mac only)

final class ListeningStats: ObservableObject {
    struct Play: Codable, Equatable {
        let title: String
        let artist: String
        let date: Date
        let seconds: Double
    }

    struct Summary: Equatable {
        var minutes = 0
        var plays = 0
        var artists: [(name: String, plays: Int)] = []
        var tracks: [(title: String, artist: String, plays: Int)] = []
        var days: [Double] = []

        static func == (a: Summary, b: Summary) -> Bool {
            a.minutes == b.minutes && a.plays == b.plays && a.days == b.days
                && a.artists.map(\.name) == b.artists.map(\.name) && a.tracks.map(\.title) == b.tracks.map(\.title)
        }
    }

    /// A play counts once the track has really been listened to for this long.
    static let threshold: Double = 30
    static let retention: TimeInterval = 60 * 60 * 24 * 60

    @Published private(set) var plays: [Play] = []
    @Published var enabled: Bool {
        didSet {
            defaults.set(enabled, forKey: "hiloStatsEnabled")
            if !enabled { session = nil }
        }
    }
    private let defaults: UserDefaults
    private var session: (key: String, title: String, artist: String, started: Date, listened: Double, last: Date)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: "hiloStatsEnabled") as? Bool ?? true
        if let data = defaults.data(forKey: "hiloListening"),
           let saved = try? JSONDecoder().decode([Play].self, from: data) {
            plays = saved
        }
    }

    /// Called a few times per second with what is playing.
    func observe(_ track: Track?, now: Date = Date()) {
        guard enabled else { return }
        guard let track, !track.title.isEmpty else { flush(); return }
        let key = track.title + "\u{1F}" + track.artist
        if session?.key != key {
            flush()
            session = (key, track.title, track.artist, now, 0, now)
        }
        guard var current = session else { return }
        if track.playing {
            // Cap each step so sleep or a stalled timer never counts as listening.
            current.listened += min(2, max(0, now.timeIntervalSince(current.last)))
        }
        current.last = now
        session = current
    }

    /// Records the current track if it was listened to long enough.
    func flush() {
        guard let current = session else { return }
        session = nil
        guard current.listened >= Self.threshold else { return }
        let cutoff = current.last.addingTimeInterval(-Self.retention)
        plays = plays.filter { $0.date > cutoff } + [Play(title: current.title, artist: current.artist,
                                                          date: current.started, seconds: current.listened)]
        save()
    }

    func reset() {
        plays = []
        session = nil
        save()
    }

    func summary(days: Int = 7, now: Date = Date(), calendar: Calendar = .current) -> Summary {
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: calendar.startOfDay(for: now)) ?? now
        let recent = plays.filter { $0.date >= start && $0.date <= now }
        var summary = Summary()
        summary.plays = recent.count
        summary.minutes = Int((recent.reduce(0) { $0 + $1.seconds } / 60).rounded())
        let byArtist = Dictionary(grouping: recent, by: \.artist).filter { !$0.key.isEmpty }
        summary.artists = byArtist.map { ($0.key, $0.value.count) }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
            .prefix(5).map { (name: $0.0, plays: $0.1) }
        let byTrack = Dictionary(grouping: recent) { $0.title + "\u{1F}" + $0.artist }
        summary.tracks = byTrack.values.map { ($0[0].title, $0[0].artist, $0.count) }
            .sorted { $0.2 != $1.2 ? $0.2 > $1.2 : $0.0 < $1.0 }
            .prefix(5).map { (title: $0.0, artist: $0.1, plays: $0.2) }
        summary.days = (0..<days).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
            return recent.filter { calendar.isDate($0.date, inSameDayAs: day) }.reduce(0) { $0 + $1.seconds } / 60
        }
        return summary
    }

    private func save() {
        if let data = try? JSONEncoder().encode(plays) { defaults.set(data, forKey: "hiloListening") }
    }
}

// MARK: - Bug reports

enum BugReport {
    /// A prefilled GitHub issue. Only technical details: no name, no file, no listening data.
    static func url(version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") -> URL {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let body = """
            **Ce qui se passe**


            **Ce que j’attendais**


            **Étapes pour reproduire**
            1.

            ---
            Hilo \(version) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion) · \(model) · \(architecture)

            <details><summary>Autorisations</summary>

            ```
            \(Permission.report())
            ```
            </details>
            """
        var components = URLComponents(string: "https://github.com/\(Updater.repository)/issues/new")!
        components.queryItems = [
            URLQueryItem(name: "labels", value: "bug"),
            URLQueryItem(name: "title", value: "[Bug] "),
            URLQueryItem(name: "body", value: body)
        ]
        return components.url!
    }

    static var model: String {
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        guard size > 0 else { return "Mac" }
        var value = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &value, &size, nil, 0)
        return String(cString: value)
    }

    static var architecture: String {
        #if arch(arm64)
        "Apple Silicon"
        #else
        "Intel"
        #endif
    }
}
