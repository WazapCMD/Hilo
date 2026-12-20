import AppKit
import SwiftUI

enum Player: String, CaseIterable {
    case spotify = "com.spotify.client"
    case appleMusic = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Musique" }
    var bundleID: String { rawValue }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    var isInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) != nil }

    fileprivate var stateScript: String {
        let cover = self == .spotify ? "set coverURL to artwork url of itemNow" : ""
        return """
            set stateNow to player state as text
            if stateNow is "stopped" then return {}
            set itemNow to current track
            if itemNow is missing value then return {}
            set coverURL to ""
            try
                \(cover)
            end try
            return {name of itemNow, artist of itemNow, album of itemNow, coverURL, duration of itemNow, player position, stateNow, sound volume}
            """
    }
}

struct Track {
    var source: Player = .spotify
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

    /// Identifies the cover to load: a URL for Spotify, the album for Apple Music.
    var artworkID: String? {
        if let artwork { return artwork.absoluteString }
        return source == .appleMusic ? "music:" + artist + "|" + album : nil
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
            if oldValue?.artworkID != track?.artworkID { loadArtwork(for: track) }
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
    @Published private(set) var status = "Ouvre Spotify ou Musique et lance un morceau."
    @Published private(set) var demo = false
    /// Spotify volume, 0…100. Nil until Spotify reports it.
    @Published private(set) var volume: Double?
    @Published private(set) var volumeVisible = false
    private var volumeTouched = Date.distantPast
    private var volumeHide: DispatchWorkItem?
    private var volumeSend: DispatchWorkItem?
    private let queue = DispatchQueue(label: "fr.nael.ilot.spotify")
    /// Commands get their own lane so a slow state reading never delays a press.
    private let commands = DispatchQueue(label: "fr.nael.ilot.spotify.commands", qos: .userInitiated)
    private var reading = false
    /// When the last play/pause/skip was sent; readings started earlier are stale.
    private var lastCommand = Date.distantPast
    private var readAgain = false
    private(set) var permissionDenied = false

    static let spotifyID = "com.spotify.client"
    /// The player Hilo last saw playing; commands go there.
    private(set) var source: Player = .spotify

    private static let demoLyrics: [LyricLine] = [
        "Les phares glissent sur la mer", "Le vent porte nos voix", "Sous les étoiles du port",
        "La ville respire encore", "On garde la lumière", "Jusqu’au bout de la nuit"
    ].enumerated().flatMap { index, text in
        (0..<6).map { round in LyricLine(time: Double(round * 36 + index * 6), text: text) }
    }.sorted { $0.time < $1.time }

    func setDemo(_ enabled: Bool) {
        demo = enabled
        track = enabled ? .demo : nil
        if enabled {
            track?.measured = Date()
            volume = 64
            lyricLines = Self.demoLyrics
        }
        else { refresh() }
    }

    func refresh(retry: Bool = false, retainOnFailure: Bool = false) {
        if retry { permissionDenied = false }
        guard !demo else { return }
        guard !reading else {
            readAgain = true
            return
        }
        let running = Player.allCases.filter(\.isRunning)
        guard !running.isEmpty else {
            track = nil
            status = "Ouvre Spotify ou Musique et lance un morceau."
            return
        }
        guard !permissionDenied else { return }
        reading = true
        let started = Date()
        let preferred = source
        queue.async {
            var results: [(player: Player, track: Track?, volume: Int32?, error: Int?)] = []
            for player in running {
                let (reply, error) = Self.script(player.stateScript, in: player)
                let current = reply.flatMap { Self.parse($0, from: player) }
                let reportedVolume = reply.flatMap { $0.numberOfItems >= 8 ? $0.atIndex(8)?.int32Value : nil }
                results.append((player, current, reportedVolume, error))
            }
            // Prefer whatever is playing, then the player used last, then any track at all.
            let chosen = results.first { $0.track?.playing == true }
                ?? results.first { $0.player == preferred && $0.track != nil }
                ?? results.first { $0.track != nil }
                ?? results.first { $0.player == preferred } ?? results[0]
            DispatchQueue.main.async {
                self.reading = false
                guard !self.demo else { return }
                // A command went out while reading: this state predates it, read again.
                if started < self.lastCommand || self.readAgain {
                    self.readAgain = false
                    self.refresh(retainOnFailure: true)
                    if started < self.lastCommand { return }
                }
                let player = chosen.player
                self.source = player
                self.permissionDenied = chosen.error == -1743
                if chosen.error == nil || !retainOnFailure { self.track = chosen.track }
                if let reportedVolume = chosen.volume, Date().timeIntervalSince(self.volumeTouched) > 1.5 {
                    let value = Double(reportedVolume)
                    if self.volume != value { self.volume = value }
                }
                switch chosen.error {
                case -1743: self.status = "macOS bloque l’accès de Hilo à \(player.name). Autorise-le dans Automatisation, puis réessaie."
                case -1712: self.status = "\(player.name) ne répond pas. Rouvre l’app puis réessaie."
                case nil: self.status = "Lance un morceau dans Spotify ou Musique."
                default: self.status = "Impossible de lire l’état de \(player.name). Rouvre l’app puis réessaie."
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
        if command == .toggle, var current = track {
            // Show the new state at once; the next reading confirms it.
            current.position = current.elapsed(at: Date())
            current.playing.toggle()
            current.measured = Date()
            track = current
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

    /// Nudges the volume (e.g. from a scroll gesture) and shows the volume meter briefly.
    func adjustVolume(by delta: Double) {
        guard track != nil, delta.isFinite, delta != 0 else { return }
        let next = min(100, max(0, (volume ?? 50) + delta))
        volumeTouched = Date()
        if volume != next { volume = next }
        if !volumeVisible { volumeVisible = true }
        volumeHide?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.volumeVisible = false }
        volumeHide = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: hide)
        guard !demo else { return }
        volumeSend?.cancel()
        let level = Int(next.rounded())
        let send = DispatchWorkItem { [weak self] in
            guard let self, self.source.isRunning else { return }
            let player = self.source
            self.queue.async { _ = Self.script("set sound volume to \(level)", in: player) }
        }
        volumeSend = send
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: send)
    }

    /// The synced lyric line playing right now, if lyrics are loaded.
    func lyric(at date: Date) -> String? {
        guard let track, !lyricLines.isEmpty else { return nil }
        let elapsed = track.elapsed(at: date)
        guard let line = lyricLines.last(where: { $0.time <= elapsed + 0.2 }) else { return nil }
        let text = line.text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? "♪" : text
    }

    private func sendPlaybackCommand(_ command: String) {
        let player = source
        guard player.isRunning else { return }
        lastCommand = Date()
        commands.async {
            _ = Self.script(command, in: player)
            DispatchQueue.main.async {
                self.lastCommand = Date()
                self.refresh(retainOnFailure: true)
            }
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

    private func loadArtwork(for track: Track?) {
        coverRequest?.cancel()
        coverRequest = nil
        artwork = nil
        guard let track, let key = track.artworkID else { return }
        if let url = track.artwork {
            coverRequest = URLSession.shared.dataTask(with: url) { [weak self] data, response, _ in
                guard let data, let response = response as? HTTPURLResponse,
                      (200..<300).contains(response.statusCode) else { return }
                let result = Artwork(data: data)
                DispatchQueue.main.async {
                    guard let self, self.track?.artworkID == key else { return }
                    self.artwork = result
                }
            }
            coverRequest?.resume()
        } else if track.source == .appleMusic {
            queue.async {
                let (reply, _) = Self.script("""
                    if (count of artworks of current track) is 0 then return ""
                    return raw data of artwork 1 of current track
                    """, in: .appleMusic)
                let data = reply?.data ?? Data()
                let result = data.count > 16 ? Artwork(data: data) : nil
                DispatchQueue.main.async {
                    guard self.track?.artworkID == key else { return }
                    self.artwork = result
                }
            }
        }
    }

    private static func script(_ body: String, in player: Player) -> (NSAppleEventDescriptor?, Int?) {
        var error: NSDictionary?
        let source = """
            with timeout of 3 seconds
                tell application id "\(player.bundleID)"
                    \(body)
                end tell
            end timeout
            """
        let reply = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return (reply, error?[NSAppleScript.errorNumber] as? Int)
    }

    static func parse(_ reply: NSAppleEventDescriptor, from player: Player) -> Track? {
        guard reply.numberOfItems >= 7,
              let title = reply.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        let url = reply.atIndex(4)?.stringValue.flatMap { URL(string: $0) }
        let rawDuration = reply.atIndex(5)?.doubleValue ?? 0
        return Track(
            source: player,
            title: title, artist: reply.atIndex(2)?.stringValue ?? "",
            album: reply.atIndex(3)?.stringValue ?? "",
            artwork: url?.scheme == "https" ? url : nil,
            duration: player == .spotify ? rawDuration / 1000 : rawDuration,
            position: reply.atIndex(6)?.doubleValue ?? 0,
            playing: reply.atIndex(7)?.stringValue == "playing"
        )
    }
}
