import AppKit
import Combine

struct BrowserVideoSnapshot: Decodable, Equatable {
    let title: String
    let url: String
    let playing: Bool

    var host: String? {
        guard let page = URLComponents(string: url), ["https", "http"].contains(page.scheme ?? "") else { return nil }
        return page.host
    }

    var thumbnail: URL? {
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

    @Published private(set) var current: BrowserVideoSnapshot? {
        didSet {
            if oldValue?.thumbnail != current?.thumbnail { loadArtwork(current?.thumbnail) }
        }
    }
    @Published private(set) var artwork: Artwork?
    private var artworkRequest: URLSessionDataTask?
    private(set) var lastObservation = Date.distantPast
    @Published private(set) var browser: Browser?
    @Published private(set) var status = ""
    @Published private(set) var controlling = false
    private var reading = false
    private var retryAfter = Date.distantPast
    private var generation = UUID()
    private let queue = DispatchQueue(label: "fr.nael.ilot.browser-video", qos: .utility)

    init() {
        browser = UserDefaults.standard.string(forKey: "ilotVideoBrowser").flatMap(Browser.init(rawValue:))
    }

    func toggle(_ choice: Browser) {
        browser = browser == choice ? nil : choice
        UserDefaults.standard.set(browser?.rawValue, forKey: "ilotVideoBrowser")
        generation = UUID()
        retryAfter = .distantPast
        reading = false
        controlling = false
        current = nil
        status = ""
    }

    func refresh(pinnedTo pinnedURL: String? = nil) {
        guard let browser, !reading, !controlling, Date() >= retryAfter else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.rawValue).isEmpty else {
            if current != nil { current = nil }
            return
        }
        let request = generation
        reading = true
        queue.async { [weak self] in
            let (reply, error) = Self.script(Self.snapshotScript, in: browser)
            let snapshot = reply?.data(using: .utf8).flatMap {
                try? JSONDecoder().decode(BrowserVideoSnapshot.self, from: $0)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.reading = false
                if error != nil { self.retryAfter = Date().addingTimeInterval(30) }
                if let snapshot, snapshot.host != nil,
                   pinnedURL == nil || pinnedURL == snapshot.url,
                   snapshot.playing || self.current?.url == snapshot.url {
                    self.lastObservation = Date()
                    if self.current != snapshot { self.current = snapshot }
                } else if self.current != nil {
                    self.current = nil
                }
                let message = error == -1743
                    ? "Autorise \(browser.name) dans Confidentialité et sécurité › Automatisation."
                    : error != nil ? "Vérifie l’option JavaScript des événements Apple dans \(browser.name)." : ""
                if self.status != message { self.status = message }
            }
        }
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

        guard let browser, let current, !controlling,
              pinnedURL == nil || pinnedURL == current.url,
              let data = try? JSONEncoder().encode(current.url),
              let target = String(data: data, encoding: .utf8) else { return }
        let request = generation
        controlling = true
        let code = """
            (() => {
                if (location.href !== \(target)) return "unavailable";
                \(Self.findVideo)
                if (!video) return "unavailable";
                if (\(current.playing ? "true" : "false")) video.pause();
                else video.play().catch(() => {});
                return "ok";
            })()
            """
        queue.async { [weak self] in
            let (result, _) = Self.script(code, in: browser)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == request else { return }
                self.controlling = false
                if result != "ok" { self.status = "Rouvre l’onglet de la vidéo pour la contrôler." }
                self.refresh(pinnedTo: pinnedURL)
            }
        }
    }

    private static let findVideo = """
        const videos = Array.from(document.querySelectorAll("video")).filter(item =>
            item.readyState >= 2 && !item.ended && item.videoWidth > 0);
        const video = videos.find(item => !item.paused) || videos[0];
        """

    private static let snapshotScript = """
        (() => {
            \(findVideo)
            if (!video || !["https:", "http:"].includes(location.protocol)) return "";
            return JSON.stringify({
                title: (document.title || location.hostname).slice(0, 180),
                url: location.href,
                playing: !video.paused
            });
        })()
        """

    private static func appleScriptString(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n") + "\""
    }

    private static func script(_ javaScript: String, in browser: Browser) -> (String?, Int?) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: browser.rawValue).isEmpty else {
            return (nil, nil)
        }
        let source = """
            with timeout of 2 seconds
                tell application id "\(browser.rawValue)"
                    if (count of windows) is 0 then return ""
                    return \(browser.run(javaScript))
                end tell
            end timeout
            """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return (result?.stringValue, error?[NSAppleScript.errorNumber] as? Int)
    }
}
