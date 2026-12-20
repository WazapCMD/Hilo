import AppKit
import Combine

struct BrowserVideoSnapshot: Decodable, Equatable {
    let title: String
    let url: String
    let playing: Bool
    /// Filled from the page's Media Session (YouTube Music, Deezer, SoundCloud, Spotify web…).
    var artist: String? = nil
    var artwork: String? = nil
    var audioOnly: Bool? = nil

    var host: String? {
        guard let page = URLComponents(string: url), ["https", "http"].contains(page.scheme ?? "") else { return nil }
        return page.host
    }

    var thumbnail: URL? {
        if let artwork, let cover = URL(string: artwork), cover.scheme == "https" { return cover }
        guard let host, let page = URLComponents(string: url) else { return nil }
        let id: String?
        switch host {
        case "www.youtube.com", "youtube.com", "m.youtube.com":
            if page.path == "/watch" { id = page.queryItems?.first(where: { $0.name == "v" })?.value }
            else if page.path.hasPrefix("/shorts/") { id = page.path.split(separator: "/").last.map(String.init) }
            else { id = nil }
        case "youtu.be": id = page.path.split(separator: "/").first.map(String.init)
        default: id = nil
        }
        guard let id, id.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://i.ytimg.com/vi/\(id)/hqdefault.jpg")
    }

}

final class BrowserVideo: ObservableObject {
    enum Browser: String, CaseIterable {
        case chrome = "com.google.Chrome"
        case safari = "com.apple.Safari"

        var name: String { self == .chrome ? "Chrome" : "Safari" }

        fileprivate var tab: String {
            self == .chrome ? "active tab of front window" : "current tab of front window"
        }

        fileprivate func run(_ javaScript: String) -> String {
            let code = BrowserVideo.appleScriptString(javaScript)
            return self == .chrome
                ? "execute (\(tab)) javascript \(code)"
                : "do JavaScript \(code) in (\(tab))"
        }
    }

    enum Connection: Equatable {
        case checking, browserClosed, noWindow, noVideo, automationDenied, javaScriptDisabled, timedOut, failed, ready

        static func fromError(_ number: Int, message: String?) -> Self {
            switch number {
            case -1743: return .automationDenied
            case -1712: return .timedOut
            case -600, -609: return .browserClosed
            default:
                let description = message?.lowercased() ?? ""
                if description.contains("javascript") &&
                    ["apple events", "événements apple", "applescript", "apple-event"].contains(where: description.contains) {
                    return .javaScriptDisabled
                }
                return .failed
            }
        }

        func message(browser: Browser) -> String {
            switch self {
            case .checking: return "Recherche d’une vidéo dans \(browser.name)…"
            case .browserClosed: return "Ouvre \(browser.name), puis une vidéo."
            case .noWindow: return "Ouvre une fenêtre de \(browser.name) contenant une vidéo."
            case .noVideo: return "Aucune vidéo détectée dans l’onglet actif."
            case .automationDenied: return "macOS bloque l’accès de Hilo à \(browser.name). Autorise-le dans Automatisation, puis réessaie."
            case .javaScriptDisabled:
                if browser == .chrome {
                    return "Dans Chrome, ouvre Présentation › Options pour les développeurs, puis autorise JavaScript dans les événements AppleScript."
                }
                return "Dans Safari, active le menu Développement, puis autorise JavaScript depuis les événements Apple."
            case .timedOut: return "\(browser.name) ne répond pas. Rouvre l’onglet vidéo, puis réessaie."
            case .failed: return "Impossible de lire l’état de la vidéo. Rouvre son onglet, puis réessaie."
            case .ready: return ""
            }
        }
    }

    private struct ScriptResult {
        var value: String?
        var error: Int?
        var message: String?
    }

    @Published private(set) var current: BrowserVideoSnapshot? {
        didSet {
            if oldValue?.thumbnail != current?.thumbnail { loadArtwork(current?.thumbnail) }
        }
    }
    @Published private(set) var artwork: Artwork?
    private var artworkRequest: URLSessionDataTask?
    private(set) var lastObservation = Date.distantPast
    @Published private(set) var browser: Browser?
    @Published private(set) var connection: Connection = .checking
    @Published private(set) var playbackError = false
    @Published private(set) var controlling = false
    private var reading = false
    private var expectedPlayback: Bool?
    /// A play/pause press that arrived while another was still being sent; replayed right after.
    private var pendingToggle: String??
    private var retryAfter = Date.distantPast
    private var generation = UUID()
    private let queue = DispatchQueue(label: "fr.nael.ilot.browser-video", qos: .utility)

    init() {
        browser = Showcase.active ? nil : UserDefaults.standard.string(forKey: "ilotVideoBrowser").flatMap(Browser.init(rawValue:))
    }

    func toggle(_ choice: Browser) {
        browser = browser == choice ? nil : choice
        UserDefaults.standard.set(browser?.rawValue, forKey: "ilotVideoBrowser")
        generation = UUID()
        retryAfter = .distantPast
        reading = false
        controlling = false
        current = nil
        setConnection(.checking)
        playbackError = false
        expectedPlayback = nil
    }

    func retry() {
        retryAfter = .distantPast
        playbackError = false
        setConnection(.checking)
        refresh()
    }

    private func setConnection(_ value: Connection) {
        if connection != value { connection = value }
    }

    func refresh(pinnedTo pinnedURL: String? = nil) {
        // Once access is granted in System Settings, try again at once instead of waiting.
        if let browser, connection == .automationDenied, Date() < retryAfter,
           Permission(rawValue: browser == .chrome ? "chrome" : "safari")?.status == .granted {
            retryAfter = .distantPast
        }
        guard let browser, !reading, !controlling, Date() >= retryAfter else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.rawValue).isEmpty else {
            if current != nil { current = nil }
            setConnection(.browserClosed)
            return
        }
        let request = generation
        reading = true
        queue.async { [weak self] in
            let result = Self.script(Self.snapshotScript, in: browser)
            let snapshot = result.value?.data(using: .utf8).flatMap {
                try? JSONDecoder().decode(BrowserVideoSnapshot.self, from: $0)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.reading = false
                if let error = result.error {
                    self.retryAfter = Date().addingTimeInterval(error == -1743 ? 10 : 30)
                    self.setConnection(.fromError(error, message: result.message))
                } else if let snapshot, snapshot.host != nil, pinnedURL == nil || pinnedURL == snapshot.url {
                    self.lastObservation = Date()
                    if let expected = self.expectedPlayback {
                        self.playbackError = snapshot.playing != expected
                        self.expectedPlayback = nil
                    } else if self.current != snapshot, self.playbackError {
                        self.playbackError = false
                    }
                    if self.current != snapshot { self.current = snapshot }
                    self.setConnection(.ready)
                    return
                } else if result.value == Self.noWindowMarker {
                    self.setConnection(.noWindow)
                } else if result.value == "" || snapshot != nil {
                    self.setConnection(.noVideo)
                } else {
                    self.setConnection(.failed)
                }
                self.expectedPlayback = nil
                if self.current != nil { self.current = nil }
                if self.playbackError { self.playbackError = false }
            }
        }
    }

    /// Runs the page reader once, synchronously, and describes the outcome (for diagnostics).
    static func diagnose(_ browser: Browser) -> String {
        let result = script(snapshotScript, in: browser)
        if let error = result.error { return "erreur \(error) \(result.message ?? "")" }
        return String((result.value ?? "nil").prefix(300))
    }

    func hasRecentPlayback(for url: String? = nil) -> Bool {
        guard let current, current.playing, url == nil || url == current.url else { return false }
        return Date().timeIntervalSince(lastObservation) < 10
    }

    private func loadArtwork(_ url: URL?) {
        artworkRequest?.cancel()
        artwork = nil
        guard let url else { return }
        artworkRequest = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let data, let decoded = Artwork(data: data) else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.current?.thumbnail == url else { return }
                self.artwork = decoded
            }
        }
        artworkRequest?.resume()
    }

    func togglePlayback(pinnedTo pinnedURL: String? = nil) {
        guard let browser, let current, pinnedURL == nil || pinnedURL == current.url else { return }
        // Never drop a press: if one is still being sent, play it right after.
        guard !controlling else {
            pendingToggle = .some(pinnedURL)
            return
        }
        let request = generation
        controlling = true
        playbackError = false
        // Toggle from the element's real state, not from the last reading, which may be stale.
        let code = """
            (() => {
                \(Self.findVideo)
                if (!video) return "unavailable";
                if (video.paused) { video.play().catch(() => {}); return "playing"; }
                video.pause();
                return "paused";
            })()
            """
        queue.async { [weak self] in
            // Aim at the tab that plays the video, even if another tab or window is in front.
            let result = Self.script(code, in: browser, url: current.url)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.controlling = false
                switch result.value {
                case "playing": self.expectedPlayback = true
                case "paused": self.expectedPlayback = false
                default: self.expectedPlayback = nil
                }
                self.playbackError = self.expectedPlayback == nil
                if let pending = self.pendingToggle {
                    self.pendingToggle = nil
                    self.togglePlayback(pinnedTo: pending)
                } else {
                    self.refresh(pinnedTo: pinnedURL)
                }
            }
        }
    }

    private static let findVideo = """
        const videos = Array.from(document.querySelectorAll("video, audio")).filter(item =>
            item.readyState >= 2 && !item.ended && (item.tagName === "AUDIO" || item.videoWidth > 0));
        const video = videos.find(item => !item.paused) || videos[0];
        """

    private static let snapshotScript = """
        (() => {
            \(findVideo)
            if (!["https:", "http:"].includes(location.protocol)) return "";
            const session = navigator.mediaSession;
            const meta = session && session.metadata;
            if (!video && !(meta && session.playbackState === "playing")) return "";
            const art = meta && meta.artwork && meta.artwork.length ? meta.artwork[meta.artwork.length - 1].src : null;
            return JSON.stringify({
                title: ((meta && meta.title) || document.title || location.hostname).slice(0, 180),
                artist: meta && meta.artist ? String(meta.artist).slice(0, 120) : null,
                artwork: art && art.startsWith("https:") ? art.slice(0, 600) : null,
                audioOnly: !video || video.tagName === "AUDIO",
                url: location.href,
                playing: video ? !video.paused : session.playbackState === "playing"
            });
        })()
        """

    private static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n") + "\""
    }

    private static let noWindowMarker = "hilo:no-window"

    private static func script(_ javaScript: String, in browser: Browser, url: String? = nil) -> ScriptResult {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.rawValue).isEmpty else {
            return ScriptResult(error: -600)
        }
        let code = appleScriptString(javaScript)
        // With a URL, run in the tab showing it (any window), falling back to the front tab.
        let lookup = url.map { url in
            let run = browser == .chrome ? "execute candidate javascript \(code)" : "do JavaScript \(code) in candidate"
            return """
                repeat with candidateWindow in windows
                    repeat with candidate in tabs of candidateWindow
                        if (URL of candidate) is \(appleScriptString(url)) then return \(run)
                    end repeat
                end repeat
                """
        } ?? ""
        let source = """
            with timeout of 2 seconds
                tell application id "\(browser.rawValue)"
                    if (count of windows) is 0 then return "\(noWindowMarker)"
                    \(lookup)
                    return \(browser.run(javaScript))
                end tell
            end timeout
            """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return ScriptResult(value: result?.stringValue, error: error?[NSAppleScript.errorNumber] as? Int,
                            message: error?[NSAppleScript.errorMessage] as? String)
    }
}
