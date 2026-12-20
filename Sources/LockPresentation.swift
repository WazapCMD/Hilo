import AppKit
import OSLog
import SwiftUI

private final class LockMusicPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class LockPresentation {
    private lazy var artworkSpace = LockDisplaySpace(absoluteLevel: 400)
    private var window: NSPanel?
    private var transport: NSPanel?
    private var signIn: NSPanel?
    private var showingNativeSignIn = false
    private var mouseDownCount: UInt32?
    private var attempted = false
    private let displayWake = DisplayWake()
    private let log = Logger(subsystem: "fr.nael.ilot", category: "verrouillage")
    /// Called with the key code when space, ← or → is pressed while the cover is shown.
    var onKey: ((UInt16) -> Void)?
    private var keyTimer: Timer?
    private var keysDown: Set<UInt16> = []

    func update(locked: Bool, music: Music, video: BrowserVideo, videoURL: String?, screen: NSScreen?) {
        guard locked else {
            remove()
            return
        }
        guard !showingNativeSignIn else { return }
        let visibleVideo = videoURL != nil && video.current?.url == videoURL
        guard let screen, videoURL == nil ? music.track != nil : visibleVideo else {
            clearPanels()
            attempted = false
            return
        }
        if window != nil && signInWasClicked() {
            revealNativeSignIn()
            return
        }

        if window == nil, !attempted {
            attempted = true
            show(music: music, video: video, videoURL: videoURL, on: screen)
        }
        // If Spotify stops responding under lock, release the power assertion
        // once the last known playback observation is stale.
        let display = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            ?? CGMainDisplayID()
        let playing = videoURL != nil ? video.hasRecentPlayback(for: videoURL)
            : music.track.map { DisplayWake.hasRecentPlayback($0) } ?? false
        displayWake.update(playing: window != nil && playing, display: display)
    }

    private func show(music: Music, video: BrowserVideo, videoURL: String?, on screen: NSScreen) {
        guard let artworkSpace else {
            log.error("Espace SkyLight indisponible")
            return
        }
        let frame = screen.frame
        if let videoURL {
            window = makePanel(title: "Hilo — Vidéo au verrouillage", frame: frame,
                               content: VideoScene(video: video, url: videoURL, automatic: false),
                               interactive: false, space: artworkSpace)
        } else {
            window = makePanel(title: "Hilo — Scène musicale", frame: frame,
                               content: LockScene(music: music), interactive: false, space: artworkSpace)
        }
        guard window != nil else { return }
        let size = LockScene.transportSize(for: frame.size)
        let controls = NSRect(x: frame.midX - size.width / 2,
                              y: frame.maxY - frame.height * LockScene.transportY - size.height / 2,
                              width: size.width, height: size.height)
        if let videoURL {
            transport = makePanel(title: "Hilo — Commandes vidéo", frame: controls,
                                  content: VideoTransport(video: video, url: videoURL),
                                  interactive: true, space: artworkSpace)
        } else {
            transport = makePanel(title: "Hilo — Commandes Spotify", frame: controls,
                                  content: LockTransportView(music: music),
                                  interactive: true, space: artworkSpace)
        }

        let footerSize = LockScene.signInSize(for: frame.size)
        let footer = NSRect(x: frame.midX - footerSize.width / 2,
                           y: frame.maxY - frame.height * LockScene.signInY - footerSize.height / 2,
                           width: footerSize.width, height: footerSize.height)
        signIn = makePanel(title: "Hilo — Afficher la connexion macOS", frame: footer,
                          content: LockSignInLink { [weak self] in self?.revealNativeSignIn() },
                          interactive: true, space: artworkSpace)
        guard signIn != nil else {
            revealNativeSignIn()
            return
        }
        mouseDownCount = CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown)
        watchKeys()
    }

    /// macOS keeps the keyboard for its password field while locked, so the panels never get
    /// key events. The hardware key state is still readable: poll it and react on key press.
    private func watchKeys() {
        keyTimer?.invalidate()
        keysDown = [49, 123, 124].filter { CGEventSource.keyState(.hidSystemState, key: CGKeyCode($0)) }.reduce(into: []) { $0.insert($1) }
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self, self.window != nil else { return }
            for key: UInt16 in [49, 123, 124] {
                let down = CGEventSource.keyState(.hidSystemState, key: CGKeyCode(key))
                if down, !self.keysDown.contains(key) {
                    self.keysDown.insert(key)
                    self.log.notice("Touche \(key) sur l’écran verrouillé")
                    self.onKey?(key)
                } else if !down {
                    self.keysDown.remove(key)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        keyTimer = timer
    }

    private func signInWasClicked() -> Bool {
        let clicks = CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown)
        defer { mouseDownCount = clicks }
        return mouseDownCount != clicks && signIn?.frame.contains(NSEvent.mouseLocation) == true
    }

    private func revealNativeSignIn() {
        showingNativeSignIn = true
        clearPanels()
        log.notice("Retour à la connexion macOS")
    }

    private func makePanel<Content: View>(title: String, frame: NSRect, content: Content,
                                         interactive: Bool, space: LockDisplaySpace) -> NSPanel? {
        let panel = LockMusicPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.title = title
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = !interactive
        panel.becomesKeyOnlyIfNeeded = true
        panel.canBecomeVisibleWithoutLogin = true
        panel.collectionBehavior = [.stationary, .ignoresCycle]
        panel.animationBehavior = .none
        if interactive { panel.level = .floating }

        let hostingView = NSHostingView(rootView: content)
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        if space.attach(panel) { return panel }
        panel.orderOut(nil)
        return nil
    }

    func remove() {
        clearPanels()
        showingNativeSignIn = false
        attempted = false
    }

    private func clearPanels() {
        displayWake.release()
        keyTimer?.invalidate()
        keyTimer = nil
        for panel in [signIn, transport, window].compactMap({ $0 }) {
            artworkSpace?.detach(panel)
            panel.orderOut(nil)
        }
        signIn = nil
        transport = nil
        window = nil
        mouseDownCount = nil
    }
}
