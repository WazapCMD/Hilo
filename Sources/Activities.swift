import Foundation
import Combine

enum IslandTab: String, CaseIterable {
    case music = "Musique"
    case video = "Vidéo"
    case today = "Aujourd’hui"
    case clocks = "Temps"
    case shelf = "Étagère"
    case notes = "Note"
    case notices = "Alertes"
}

struct QuickTimer: Equatable {
    let ends: Date
    let total: TimeInterval

    func remaining(at date: Date) -> TimeInterval { max(0, ends.timeIntervalSince(date)) }
    var label: String { Int(total / 60) == 1 ? "1 min" : "\(Int(total / 60)) min" }
}

struct ActivityNotice: Equatable {
    enum Kind: String {
        case notice, message, call

        var symbol: String {
            switch self {
            case .notice: "bell"
            case .message: "bubble.left"
            case .call: "phone"
            }
        }

        var label: String {
            switch self {
            case .notice: "Notification"
            case .message: "Message signalé"
            case .call: "Appel signalé"
            }
        }
    }

    let kind: Kind
    let title: String
    let expires: Date
    var sender: String? = nil

    var heading: String { sender ?? kind.label }

    static func parse(_ url: URL, now: Date) -> ActivityNotice? {
        guard url.absoluteString.utf8.count <= 1600,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "ilot", parts.host == "activity", parts.path.isEmpty,
              parts.user == nil, parts.password == nil, parts.port == nil,
              parts.fragment == nil, let items = parts.queryItems else { return nil }
        let allowed = Set(["kind", "title", "seconds"])
        guard items.allSatisfy({ allowed.contains($0.name) }),
              Set(items.map(\.name)).count == items.count,
              let raw = items.first(where: { $0.name == "title" })?.value else { return nil }
        let clean = raw.components(separatedBy: .controlCharacters).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !clean.isEmpty, clean.count <= 100 else { return nil }
        let rawKind = items.first(where: { $0.name == "kind" })?.value ?? "notice"
        guard let kind = Kind(rawValue: rawKind) else { return nil }
        let rawSeconds = items.first(where: { $0.name == "seconds" })?.value ?? "15"
        guard let seconds = Int(rawSeconds), (5...120).contains(seconds) else { return nil }
        return ActivityNotice(kind: kind, title: clean, expires: now.addingTimeInterval(Double(seconds)))
    }
}

final class Activities: ObservableObject {
    @Published private(set) var notice: ActivityNotice? {
        didSet { if notice != nil { selectedTab = .notices } }
    }
    @Published var selectedTab: IslandTab = .music
    @Published var clock: AppleClockActivity?
    @Published var clockAuthorized = false
    @Published var clockCommandPending = false
    @Published var clockCommandFailed = false
    @Published var notePreview = ""
    @Published var compact = false
    /// The front app's menus reach the notch: the closed island shows everything on its right side.
    @Published var compactShifted = false
    @Published private(set) var power: PowerEvent?
    @Published private(set) var quickTimer: QuickTimer?
    private var lastPower: PowerState?

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var showsCompact: Bool { notice != nil || power != nil || quickTimer != nil || clock?.running == true }

    func startQuickTimer(minutes: Int, now: Date = Date()) {
        quickTimer = QuickTimer(ends: now.addingTimeInterval(Double(minutes) * 60), total: Double(minutes) * 60)
    }

    func cancelQuickTimer() { quickTimer = nil }

    /// Shows a notice for a finished quick timer; returns true when one just finished.
    @discardableResult
    func finishQuickTimerIfDue(now: Date = Date()) -> Bool {
        guard let timer = quickTimer, timer.ends <= now else { return false }
        quickTimer = nil
        notice = ActivityNotice(kind: .notice, title: "Minuteur de \(timer.label) terminé", expires: now.addingTimeInterval(20))
        return true
    }

    func announce(_ title: String, seconds: TimeInterval = 8, now: Date = Date()) {
        notice = ActivityNotice(kind: .notice, title: title, expires: now.addingTimeInterval(seconds))
    }

    var musicLiveActivity: Bool {
        get { defaults.object(forKey: "hiloMusicLiveActivity") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hiloMusicLiveActivity") }
    }

    var powerAlertsEnabled: Bool {
        get { defaults.object(forKey: "hiloPowerAlerts") as? Bool ?? true }
        set {
            defaults.set(newValue, forKey: "hiloPowerAlerts")
            if !newValue { power = nil }
        }
    }

    /// Feeds a new battery reading; returns true when a live activity starts.
    @discardableResult
    func updatePower(_ state: PowerState?, now: Date = Date()) -> Bool {
        defer { lastPower = state }
        guard powerAlertsEnabled, let event = PowerEvent.transition(from: lastPower, to: state, now: now) else { return false }
        power = event
        return true
    }

    var externalNoticesEnabled: Bool {
        get { defaults.bool(forKey: "ilotExternalNotices") }
        set { defaults.set(newValue, forKey: "ilotExternalNotices") }
    }

    var messagesEnabled: Bool {
        get { defaults.bool(forKey: "ilotMessagesEnabled") }
        set { defaults.set(newValue, forKey: "ilotMessagesEnabled") }
    }

    func showMessage(_ message: IncomingMessage, now: Date = Date()) {
        notice = ActivityNotice(kind: .message, title: message.preview,
                                expires: now.addingTimeInterval(22), sender: message.sender)
    }

    func clearMessages() {
        if notice?.sender != nil { notice = nil }
    }

    func checkDeadlines(now: Date = Date()) {
        if let notice, notice.expires <= now { self.notice = nil }
        if let power, power.expires <= now { self.power = nil }
    }

    func accept(_ url: URL, now: Date = Date()) {
        guard externalNoticesEnabled, let incoming = ActivityNotice.parse(url, now: now) else { return }
        notice = incoming
    }

    func clearNotice() { notice = nil }

}
