import AppKit
import SwiftUI

struct Track {
    let title: String
    let artist: String
    let album: String
    let artwork: URL?
    let duration: Double
    var position: Double
    var playing: Bool
    var measured = Date()

    func elapsed(at date: Date) -> Double {
        min(duration, max(0, position + (playing ? date.timeIntervalSince(measured) : 0)))
    }

    static let demo = Track(
        title: "Minuit sur la corniche", artist: "Marseille après minuit",
        album: "Démo d’Hilo", artwork: nil, duration: 232, position: 87, playing: true
    )
}

enum Playback: String {
    case previous = "previous track"
    case toggle = "playpause"
    case next = "next track"
}

final class Music: ObservableObject {
    @Published private(set) var track: Track? {
        didSet {
            if oldValue?.artwork != track?.artwork { loadArtwork(track?.artwork) }
            if oldValue?.title != track?.title || oldValue?.artist != track?.artist
                || oldValue?.album != track?.album || oldValue?.duration != track?.duration {
                loadLyrics()
            }
        }
    }
    @Published private(set) var artwork: Artwork?
    private var coverRequest: URLSessionDataTask?
    @Published private(set) var lyricLines: [LyricLine] = []
    private var lyricTask: Task<Void, Never>?
    private var lyricRequestID = UUID()
    private var lyricCache: [String: [LyricLine]] = [:]

    var lyricsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "lrclibLyricsEnabled") }
        set {
            UserDefaults.standard.set(newValue, forKey: "lrclibLyricsEnabled")
            loadLyrics()
        }
    }
    @Published private(set) var status = "Ouvre Spotify et lance un morceau."
    @Published private(set) var demo = false
    private let queue = DispatchQueue(label: "fr.nael.ilot.spotify")
    private var reading = false
    private(set) var permissionDenied = false

    static let spotifyID = "com.spotify.client"

    func setDemo(_ enabled: Bool) {
        demo = enabled
        track = enabled ? .demo : nil
        if enabled { track?.measured = Date() }
        else { refresh() }
    }

    func refresh(retry: Bool = false, retainOnFailure: Bool = false) {
        if retry { permissionDenied = false }
        guard !demo, !reading else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).isEmpty else {
            track = nil
            status = "Ouvre Spotify et lance un morceau."
            return
        }
        guard !permissionDenied else { return }
        reading = true
        queue.async {
            let (reply, error) = Self.script("""
                set stateNow to player state as text
                if stateNow is "stopped" then return {}
                set itemNow to current track
                if itemNow is missing value then return {}
                set coverURL to ""
                try
                    set coverURL to artwork url of itemNow
                end try
                return {name of itemNow, artist of itemNow, album of itemNow, coverURL, duration of itemNow, player position, stateNow}
            """)
            let current = reply.flatMap(Self.parse)
            DispatchQueue.main.async {
                self.reading = false
                guard !self.demo else { return }
                self.permissionDenied = error == -1743
                if error == nil || !retainOnFailure { self.track = current }
                switch error {
                case -1743: self.status = "macOS bloque l’accès de Hilo à Spotify. Autorise-le dans Automatisation, puis réessaie."
                case -1712: self.status = "Spotify ne répond pas. Rouvre Spotify puis réessaie."
                case nil: self.status = "Lance un morceau dans Spotify."
                default: self.status = "Impossible de lire l’état de Spotify. Rouvre Spotify puis réessaie."
                }
            }
        }
    }

    func control(_ command: Playback) {
        if demo {
            guard var current = track else { return }
            current.position = command == .toggle ? current.elapsed(at: Date()) : 0
            if command == .toggle { current.playing.toggle() }
            current.measured = Date()
            track = current
            return
        }
        sendPlaybackCommand(command.rawValue)
    }

    func seek(_ seconds: Double) {
        guard var current = track, seconds.isFinite, current.duration > 0 else { return }
        let position = min(current.duration, max(0, seconds))
        if demo {
            current.position = position
            current.measured = Date()
            track = current
        } else {
            let time = String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), position)
            sendPlaybackCommand("set player position to \(time)")
        }
    }

    private func sendPlaybackCommand(_ command: String) {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).isEmpty else { return }
        queue.async {
            _ = Self.script(command)
            DispatchQueue.main.async { self.refresh(retainOnFailure: true) }
        }
    }

    private func loadLyrics() {
        lyricTask?.cancel()
        lyricTask = nil
        lyricLines = []
        let requestID = UUID()
        lyricRequestID = requestID
        guard lyricsEnabled, !demo, let track else { return }
        let signature = [track.title, track.artist, track.album, String(track.duration)].joined(separator: "\u{1F}")
        if let cached = lyricCache[signature] {
            lyricLines = cached
            return
        }
        lyricTask = Task { @MainActor [weak self] in
            guard let lines = await SyncedLyrics.fetch(for: track), !Task.isCancelled,
                  let self, self.lyricRequestID == requestID else { return }
            if self.lyricCache.count >= 40 { self.lyricCache.removeAll() }
            self.lyricCache[signature] = lines
            self.lyricLines = lines
        }
    }

    private func loadArtwork(_ url: URL?) {
        coverRequest?.cancel()
        coverRequest = nil
        artwork = nil
        guard let url else { return }
        coverRequest = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
            guard let data, let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode) else { return }
            let result = Artwork(data: data)
            DispatchQueue.main.async {
                guard let self, self.track?.artwork == url else { return }
                self.artwork = result
            }
        }
        coverRequest?.resume()
    }

    private static func script(_ body: String) -> (NSAppleEventDescriptor?, Int?) {
        var error: NSDictionary?
        let source = """
            with timeout of 3 seconds
                tell application id "\(spotifyID)"
                    \(body)
                end tell
            end timeout
            """
        let reply = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return (reply, error?[NSAppleScript.errorNumber] as? Int)
    }

    private static func parse(_ reply: NSAppleEventDescriptor) -> Track? {
        guard reply.numberOfItems == 7,
              let title = reply.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        let url = reply.atIndex(4)?.stringValue.flatMap { URL(string: $0) }
        return Track(
            title: title, artist: reply.atIndex(2)?.stringValue ?? "",
            album: reply.atIndex(3)?.stringValue ?? "",
            artwork: url?.scheme == "https" ? url : nil,
            duration: (reply.atIndex(5)?.doubleValue ?? 0) / 1000,
            position: reply.atIndex(6)?.doubleValue ?? 0,
            playing: reply.atIndex(7)?.stringValue == "playing"
        )
    }
}
