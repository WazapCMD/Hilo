import AppKit
import Combine
import SwiftUI
import ApplicationServices
import UserNotifications

final class Overlay: NSPanel {
    var escape: (() -> Void)?
    override var canBecomeKey: Bool { escape != nil }

    override func cancelOperation(_ sender: Any?) { escape?() }
}

final class Controller: NSObject, NSApplicationDelegate {
    private let music = Music()
    private let video = BrowserVideo()
    private let activities = Activities()
    private let messages = MessagesMonitor()
    private var messagesAvailable: Bool?
    private var clockReadPending = false
    private var notesPreviewEnabled = false
    private let lockPresentation = LockPresentation()
    private let menuItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var island: Overlay?
    private var islandShown = false
    private var islandTargetFrame: NSRect?
    private var stage: Overlay?
    private var automaticStage = false
    private var stageVideoURL: String?
    private var lockedVideoURL: String?
    private var previewUntil = Date.distantPast
    private var lastOverIsland = Date.distantPast
    private var lastPointer: NSPoint?
    private var pointerWasInside = false
    private var nextHoverCheck = Date.distantFuture
    private var locked = false
    private var lockEventAt = Date.distantPast
    private var lockPreview = false
    private var lockObservers: [NSObjectProtocol] = []
    private var suppressed = false
    private var sessionActive = true
    private var displayAwake = true
    private var lastDismissal = Date.distantPast
    private var refreshTimer: Timer?
    private var idleTimer: Timer?
    private var hoverTimer: Timer?
    private var updates: AnyCancellable?
    private var activityUpdates: AnyCancellable?
    private var videoUpdates: AnyCancellable?
    private var welcomeWindow: NSWindow?
    private var scrollMonitor: Any?
    private var swipeDistance: CGFloat = 0
    private var swipeFired = false
    private var showCoverWhenLocked: Bool {
        get { UserDefaults.standard.bool(forKey: "liveLockCoverEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "liveLockCoverEnabled") }
    }
    private var idleEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "idleEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "idleEnabled") }
    }

    private var screen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: ["liveLockCoverEnabled": false])
        menuItem.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Hilo")
        rebuildMenu()
        updates = music.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                self?.checkHover()
                self?.updateLockPresentation()
            }
        }
        activityUpdates = activities.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.checkHover() }
        }
        videoUpdates = video.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                self?.checkHover()
                self?.updateLockPresentation()
            }
        }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["ilot.timer"])
        activities.updatePower(PowerState.current())
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let island = self.island, event.window === island, self.islandShown,
                  !self.activities.compact else { return event }
            self.handleScroll(event)
            return nil
        }
        pollClock()
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(sessionResigned), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sessionResumed), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displaySlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(displayWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let events = DistributedNotificationCenter.default()
        lockObservers = [
            events.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                self?.receiveLockEvent(true)
            },
            events.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                self?.receiveLockEvent(false)
            }
        ]
        if CommandLine.arguments.contains("--demo") { music.setDemo(true) }
        updateLockPresentation()
        checkLock()
        if CommandLine.arguments.contains("--lock-preview") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                self?.previewLockComposition()
            }
        }
        if CommandLine.arguments.contains("--expanded") { previewIsland() }
        if CommandLine.arguments.contains("--stage") { showStage() }
        let previewFlags = ["--demo", "--expanded", "--stage", "--lock-preview"]
        if CommandLine.arguments.contains("--welcome") ||
            (!UserDefaults.standard.bool(forKey: "hiloWelcomeSeen") && !previewFlags.contains(where: CommandLine.arguments.contains)) {
            showWelcome()
        }
        rebuildMenu()
        if welcomeWindow?.isVisible != true {
            music.refresh()
            if sessionActive, !locked { video.refresh() }
        }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.sessionActive || self.locked, self.displayAwake else { return }
            if self.welcomeWindow?.isVisible != true {
                self.music.refresh(retainOnFailure: self.locked)
            }
            self.pollMessages()
            self.pollClock()
            if self.sessionActive, !self.locked, self.activities.updatePower(PowerState.current()) { self.checkHover() }
            if self.sessionActive, !self.locked, self.welcomeWindow?.isVisible != true { self.video.refresh() }
            if self.locked, self.showCoverWhenLocked, let url = self.lockedVideoURL {
                self.video.refresh(pinnedTo: url)
            }
            if self.notesPreviewEnabled, !self.locked, self.islandShown,
               !self.activities.compact, self.activities.selectedTab == .notes {
                self.readAppleNote(requestAccess: false)
            }
        }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            self?.checkLock()
            self?.updateLockPresentation()
            self?.checkIdle()
            self?.activities.checkDeadlines()
        }
        let hover = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.checkPointerChange() }
        hover.tolerance = 0.015
        RunLoop.main.add(hover, forMode: .common)
        hoverTimer = hover
    }

    func applicationWillTerminate(_ notification: Notification) {
        lockPresentation.remove()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { activities.accept(url) }
        checkHover()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        previewIsland()
        return false
    }

    private func panel(level: NSWindow.Level) -> Overlay {
        let panel = Overlay(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        return panel
    }

    private func checkPointerChange() {
        guard sessionActive, displayAwake, !locked, stage == nil, !suppressed else { return }
        let location = NSEvent.mouseLocation
        let now = Date()
        if location != lastPointer || now >= nextHoverCheck {
            checkHover(now: now, location: location)
        }
    }

    private func checkHover(now: Date = Date(), location: NSPoint = NSEvent.mouseLocation) {
        nextHoverCheck = .distantFuture
        lastPointer = location
        guard sessionActive, displayAwake, !locked, stage == nil, !suppressed, welcomeWindow?.isVisible != true, let screen else {
            pointerWasInside = false
            setIslandVisible(false, animated: false)
            return
        }
        let previewing = now < previewUntil
        let housingWidth = screen.auxiliaryTopRightArea.flatMap { right in
            screen.auxiliaryTopLeftArea.map { right.minX - $0.maxX }
        } ?? 0
        let layout = IslandLayout(screen: screen.frame, visible: screen.visibleFrame,
                                  notch: screen.safeAreaInsets.top, housingWidth: housingWidth)
        let currentFrame = islandTargetFrame ?? layout.compact
        let overPanel = islandShown && currentFrame.insetBy(dx: -4, dy: -5).contains(location)
        let inside = layout.trigger.contains(location) || overPanel
        if inside || pointerWasInside { lastOverIsland = now }
        pointerWasInside = inside
        let graceEnds = lastOverIsland.addingTimeInterval(0.18)
        let expanded = inside || previewing || now < graceEnds
        if !inside {
            if previewing { nextHoverCheck = previewUntil }
            if now < graceEnds { nextHoverCheck = min(nextHoverCheck, graceEnds) }
        }
        let musicLive = activities.musicLiveActivity && music.track?.playing == true
        guard expanded || activities.showsCompact || musicLive || video.current?.playing == true else {
            setIslandVisible(false)
            return
        }
        if expanded, activities.compact, activities.notice == nil, activities.clock?.isStopwatch == true {
            activities.selectedTab = .clocks
        } else if expanded, activities.compact, !activities.showsCompact, musicLive {
            activities.selectedTab = .music
        } else if expanded, activities.compact, !activities.showsCompact, video.current?.playing == true {
            activities.selectedTab = .video
        }
        if activities.compact == expanded { activities.compact = !expanded }
        let depth: CGFloat
        switch activities.selectedTab {
        case .music: depth = music.track == nil ? 130 : 194
        case .video: depth = video.current == nil ? 146 : video.playbackError ? 196 : 166
        case .clocks: depth = (activities.clock == nil ? 146 : 126) + (activities.clockCommandFailed ? 24 : 0)
        case .notes: depth = activities.notePreview.isEmpty ? 140 : 150
        case .notices: depth = activities.notice == nil ? 112 : 138
        }
        // Give each side of the notch enough room for what the compact activity shows.
        let extra: CGFloat
        if activities.notice != nil { extra = 60 }
        else if activities.power != nil { extra = 84 }
        else if activities.clock?.running == true { extra = 64 }
        else { extra = 0 }
        let frame = expanded ? layout.expanded(depth: depth) : layout.compact(extra: extra)

        if island == nil {
            let overlay = panel(level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1))
            overlay.title = "Hilo — Encoche"
            let content = IslandView(
                music: music, activities: activities, video: video, notchHeight: layout.band, hasNotch: layout.hasNotch,
                openNotes: { [weak self] in self?.openAppleNotes() },
                readNote: { [weak self] in self?.readAppleNote(requestAccess: true) },
                openClock: { [weak self] in self?.openAppleClock() },
                authorizeClock: { [weak self] in self?.authorizeAppleClock() },
                controlStopwatch: { [weak self] in self?.controlStopwatch($0) },
                openMessages: { [weak self] in self?.openMessages() },
                openSpotify: { [weak self] in self?.openSpotify() },
                retrySpotify: { [weak self] in self?.retrySpotify() },
                quitDemo: { [weak self] in if self?.music.demo == true { self?.toggleDemo() } },
                openAutomation: { [weak self] in self?.openAutomationSettings() },
                openBrowser: { [weak self] in
                    guard let self, let browser = self.video.browser else { return }
                    self.openAppleApp(browser.rawValue)
                },
                showStage: { [weak self] in self?.showStage() },
                showVideoStage: { [weak self] in self?.showVideoStage() }
            )
            let view = NSHostingView(rootView: content)
            view.sizingOptions = []
            if #available(macOS 26.0, *) {
                let glass = NSGlassEffectView()
                glass.style = .clear
                glass.cornerRadius = 26
                glass.tintColor = NSColor.black.withAlphaComponent(0.22)
                glass.appearance = NSAppearance(named: .darkAqua)
                glass.contentView = view
                overlay.contentView = glass
            } else {
                overlay.contentView = view
            }
            island = overlay
        }
        guard let island else { return }
        if islandTargetFrame != frame {
            islandTargetFrame = frame
            if islandShown, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                // Grow with a small spring overshoot, shrink with a quick ease — the island "breathes".
                let growing = frame.height * frame.width > island.frame.height * island.frame.width
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = growing ? 0.46 : 0.28
                    context.timingFunction = growing
                        ? CAMediaTimingFunction(controlPoints: 0.28, 1.32, 0.42, 1)
                        : CAMediaTimingFunction(controlPoints: 0.4, 0, 0.2, 1)
                    island.animator().setFrame(frame, display: true)
                }
            } else {
                island.setFrame(frame, display: true)
            }
        }
        setIslandVisible(true)
    }

    private func setIslandVisible(_ visible: Bool, animated: Bool = true) {
        guard let island else { return }
        guard visible != islandShown else {
            if !visible, !animated, island.isVisible { island.orderOut(nil) }
            return
        }
        islandShown = visible
        island.ignoresMouseEvents = !visible
        if !animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            island.alphaValue = visible ? 1 : 0
            if visible { island.orderFrontRegardless() } else { island.orderOut(nil) }
            return
        }
        if visible, !island.isVisible {
            island.alphaValue = 0
            island.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = visible ? 0.2 : 0.14
            context.timingFunction = CAMediaTimingFunction(name: visible ? .easeOut : .easeIn)
            island.animator().alphaValue = visible ? 1 : 0
        } completionHandler: { [weak self, weak island] in
            if let self, let island, self.island === island, !self.islandShown {
                island.orderOut(nil)
            }
        }
    }

    @objc private func showWelcome() {
        guard sessionActive, !locked else { return }
        if let welcomeWindow, welcomeWindow.isVisible {
            welcomeWindow.makeKeyAndOrderFront(nil)
            return
        }
        closeStage()
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Découvrir Hilo"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .black
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: WelcomeView(explore: { [weak self] in
            guard let self else { return }
            self.welcomeWindow?.close()
            self.music.setDemo(true)
            self.activities.selectedTab = .music
            self.rebuildMenu()
            self.previewIsland()
        }, finish: { [weak self] in
            self?.welcomeWindow?.close()
            self?.previewIsland()
        }))
        window.contentView = view
        window.setContentSize(view.fittingSize)
        window.center()
        welcomeWindow = window
        UserDefaults.standard.set(true, forKey: "hiloWelcomeSeen")
        checkHover()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func openAutomationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func previewIsland() {
        if stage != nil { closeStage() }
        previewUntil = Date().addingTimeInterval(4)
        suppressed = false
        checkHover()
    }

    @objc private func openAppleNotes() { openAppleApp("com.apple.Notes") }

    @objc private func openAppleClock() { openAppleApp("com.apple.clock") }

    private func openAppleApp(_ bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private func authorizeAppleClock() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        pollClock()
    }

    private func pollClock() {
        guard sessionActive, !locked, displayAwake else { return }
        let authorized = AXIsProcessTrusted()
        if activities.clockAuthorized != authorized { activities.clockAuthorized = authorized }
        guard !clockReadPending, !activities.clockCommandPending else { return }
        clockReadPending = true
        let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.clock")
            .first?.processIdentifier
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let windowActivity = authorized ? pid.flatMap(AppleClockActivity.read(pid:)) : nil
            let timer = AppleClockActivity.readStoredTimer()
            let showStopwatch = windowActivity?.isStopwatch == true
            let current = showStopwatch ? windowActivity : (timer ?? windowActivity)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.clockReadPending = false
                guard self.sessionActive, !self.locked, self.displayAwake, !self.activities.clockCommandPending else { return }
                if self.activities.clock != current { self.activities.clock = current }
            }
        }
    }

    private func controlStopwatch(_ command: AppleClockActivity.StopwatchCommand) {
        guard sessionActive, !locked, displayAwake, !activities.clockCommandPending else { return }
        guard AXIsProcessTrusted(),
              let clock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.clock").first else {
            activities.clockCommandFailed = true
            pollClock()
            return
        }
        activities.clockCommandFailed = false
        activities.clockCommandPending = true
        let pid = clock.processIdentifier
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let success = AppleClockActivity.controlStopwatch(pid: pid, command: command)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.activities.clockCommandPending = false
                self.activities.clockCommandFailed = !success
                self.pollClock()
            }
        }
    }

    private func readAppleNote(requestAccess: Bool) {
        guard !locked, sessionActive else { return }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Notes").isEmpty else {
            activities.notePreview = ""
            if requestAccess { openAppleNotes() }
            return
        }
        let source = """
            with timeout of 2 seconds
                tell application id "com.apple.Notes"
                    set chosenNotes to selection
                    if (count of chosenNotes) is 0 then return ""
                    set noteText to plaintext of item 1 of chosenNotes
                    if (length of noteText) > 400 then return text 1 thru 400 of noteText
                    return noteText
                end tell
            end timeout
            """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        notesPreviewEnabled = error == nil && result != nil
        let text = notesPreviewEnabled ? (result?.stringValue ?? "") : "Autorise Hilo à contrôler Notes dans Réglages Système › Automatisation."
        if activities.notePreview != text { activities.notePreview = text }
    }

    private func openMessages() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.MobileSMS") else { return }
        activities.clearNotice()
        previewUntil = .distantPast
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        checkHover()
    }

    @objc private func toggleMessages() {
        if activities.messagesEnabled {
            activities.messagesEnabled = false
            resetMessages()
        } else {
            let alert = NSAlert()
            alert.messageText = "Aperçus automatiques de Messages"
            alert.informativeText = """
                macOS exige l’accès complet au disque pour lire les nouveaux messages. Cette autorisation couvre aussi d’autres données du Mac. Hilo lit uniquement le nécessaire pour afficher un aperçu local pendant que la session est ouverte.
                """
            alert.addButton(withTitle: "Activer les aperçus")
            alert.addButton(withTitle: "Annuler")
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return }
            activities.messagesEnabled = true
            pollMessages()
        }
        rebuildMenu()
    }

    @objc private func openMessagesPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    private func resetMessages() {
        messages.reset()
        messagesAvailable = nil
        activities.clearMessages()
    }

    private func pollMessages() {
        guard activities.messagesEnabled, sessionActive, !locked, displayAwake else { return }
        messages.poll { [weak self] incoming in
            guard let self, self.activities.messagesEnabled, self.sessionActive, !self.locked, self.displayAwake else { return }
            if self.messagesAvailable != true {
                self.messagesAvailable = true
                self.rebuildMenu()
            }
            if let incoming {
                self.activities.showMessage(incoming)
                self.previewUntil = Date().addingTimeInterval(5)
                self.checkHover()
            }
        } unavailable: { [weak self] in
            guard let self, self.messagesAvailable != false else { return }
            self.messagesAvailable = false
            self.rebuildMenu()
        }
    }

    @objc private func toggleExternalNotices() {
        activities.externalNoticesEnabled.toggle()
        if !activities.externalNoticesEnabled { activities.clearNotice() }
        rebuildMenu()
    }

    @objc private func toggleHover() {
        suppressed.toggle()
        previewUntil = .distantPast
        lastOverIsland = .distantPast
        checkHover()
        rebuildMenu()
    }

    private func receiveLockEvent(_ current: Bool) {
        lockEventAt = Date()
        setLocked(current)
    }

    private func checkLock() {
        guard Date().timeIntervalSince(lockEventAt) > 1,
              let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return }
        let current = session["CGSSessionScreenIsLocked"] as? Bool == true
        setLocked(current)
    }

    private func setLocked(_ current: Bool) {
        guard locked != current else { return }
        locked = current
        lockedVideoURL = current && video.hasRecentPlayback() ? video.current?.url : nil
        previewUntil = .distantPast
        lastOverIsland = .distantPast
        if locked {
            welcomeWindow?.close()
            resetMessages()
            lockPreview = false
            closeStage()
            activities.notePreview = ""
            activities.clock = nil
        }
        checkHover()
        updateLockPresentation()
    }

    private func updateLockPresentation() {
        guard showCoverWhenLocked else {
            lockPresentation.remove()
            return
        }
        let session = locked ? CGSessionCopyCurrentDictionary() as? [String: Any] : nil
        let activeLock = session?["CGSSessionScreenIsLocked"] as? Bool == true
        lockPresentation.update(locked: activeLock, music: music, video: video,
                                videoURL: lockedVideoURL, screen: screen)
    }

    @objc private func toggleLockPresentation() {
        showCoverWhenLocked.toggle()
        updateLockPresentation()
        rebuildMenu()
    }

    @objc private func previewLockComposition() {
        guard !locked, let screen else { return }
        if let current = video.current, video.hasRecentPlayback() || music.track == nil {
            closeStage()
            presentStage(automatic: false, videoURL: current.url, previewLock: true)
            return
        }
        guard music.track != nil else {
            if CommandLine.arguments.contains("--lock-preview") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.music.track != nil else { return }
                    self.previewLockComposition()
                }
            } else {
                previewIsland()
            }
            return
        }
        closeStage()
        let panel = self.panel(level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2))
        panel.title = "Hilo — Aperçu du verrouillage"
        lockPreview = true
        panel.escape = { [weak self] in self?.closeStage() }
        let view = NSHostingView(rootView: LockScene(music: music, close: { [weak self] in self?.closeStage() }))
        view.sizingOptions = []
        panel.contentView = view
        stage = panel
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    @objc private func openSpotify() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Music.spotifyID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
        music.refresh(retry: true)
    }

    @objc private func retrySpotify() { music.refresh(retry: true) }

    @objc private func toggleLyrics() {
        music.lyricsEnabled.toggle()
        rebuildMenu()
    }

    @objc private func toggleDemo() {
        suppressed = false
        music.setDemo(!music.demo)
        rebuildMenu()
    }

    @objc private func showStage() { presentStage(automatic: false) }

    @objc private func showVideoStage() {
        guard let url = video.current?.url else {
            previewIsland()
            return
        }
        presentStage(automatic: false, videoURL: url)
    }

    private func presentStage(automatic: Bool, videoURL: String? = nil, previewLock: Bool = false) {
        guard stage == nil, sessionActive, displayAwake, !locked, let screen else { return }
        if !automatic && videoURL == nil && music.track == nil {
            previewIsland()
            return
        }
        let overlay = panel(level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2))
        overlay.title = videoURL == nil ? "Hilo — Mode musique" : "Hilo — Mode vidéo"
        overlay.ignoresMouseEvents = automatic
        if !automatic { overlay.escape = { [weak self] in self?.closeStage() } }
        let content: AnyView
        let close = { [weak self] in self?.closeStage() ?? () }
        if let videoURL {
            content = AnyView(VideoScene(video: video, url: videoURL, automatic: automatic,
                                         previewLock: previewLock, close: close))
        } else {
            content = AnyView(StageView(music: music, automatic: automatic, close: close))
        }
        let view = NSHostingView(rootView: content)
        view.sizingOptions = []
        overlay.contentView = view
        lockPreview = previewLock
        stageVideoURL = videoURL
        overlay.setFrame(screen.frame, display: true)
        automaticStage = automatic
        stage = overlay
        previewUntil = .distantPast
        lastOverIsland = .distantPast
        checkHover()
        overlay.orderFrontRegardless()
        if !automatic { overlay.makeKey() }
    }

    private func closeStage() {
        guard let stage else { return }
        stage.orderOut(nil)
        lockPreview = false
        self.stage = nil
        automaticStage = false
        stageVideoURL = nil
        lastDismissal = Date()
        checkHover()
    }

    private func checkIdle() {
        guard sessionActive, displayAwake, !locked else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        let browserInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == video.browser?.rawValue
        if automaticStage {
            let playing = stageVideoURL.map { video.hasRecentPlayback(for: $0) } ?? (music.track?.playing == true)
            if idle < 120 || !playing || (stageVideoURL != nil && browserInFront) { closeStage() }
        } else if idleEnabled, idle >= 120, Date().timeIntervalSince(lastDismissal) >= 120 {
            if video.hasRecentPlayback(), !browserInFront {
                presentStage(automatic: true, videoURL: video.current?.url)
            } else if !video.hasRecentPlayback(), music.track?.playing == true {
                presentStage(automatic: true)
            }
        }
    }

    @objc private func screensChanged() {
        if let screen, !lockPreview { stage?.setFrame(screen.frame, display: true) }
        else { closeStage() }
        setIslandVisible(false, animated: false)
        island = nil
        islandTargetFrame = nil
        checkHover()
        updateLockPresentation()
    }

    @objc private func sessionResigned() {
        sessionActive = false
        resetMessages()
        closeStage()
        checkHover()
    }

    @objc private func sessionResumed() {
        sessionActive = true
        checkHover()
    }

    @objc private func displaySlept() {
        displayAwake = false
        resetMessages()
        closeStage()
        checkHover()
    }

    @objc private func displayWoke() {
        displayAwake = true
        checkLock()
        checkHover()
        updateLockPresentation()
    }

    @objc private func toggleIdle() {
        idleEnabled.toggle()
        if !idleEnabled && automaticStage { closeStage() }
        rebuildMenu()
    }

    @objc private func toggleVideoChrome() { toggleVideo(.chrome) }

    @objc private func toggleVideoSafari() { toggleVideo(.safari) }

    private func toggleVideo(_ browser: BrowserVideo.Browser) {
        video.toggle(browser)
        activities.selectedTab = video.browser == nil ? .music : .video
        if video.browser != nil { video.refresh() }
        previewIsland()
        rebuildMenu()
    }

    /// Trackpad gestures on the open island: scroll for volume, swipe to skip tracks or switch tabs.
    private func handleScroll(_ event: NSEvent) {
        if event.phase == .began || event.phase == .mayBegin {
            swipeDistance = 0
            swipeFired = false
        }
        guard event.momentumPhase.isEmpty else { return }
        let inverted = event.isDirectionInvertedFromDevice
        let dx = event.scrollingDeltaX
        let dy = event.scrollingDeltaY
        let onMusic = activities.selectedTab == .music && music.track != nil
        if abs(dx) > abs(dy) * 1.3, !event.phase.isEmpty {
            swipeDistance += inverted ? dx : -dx
            guard !swipeFired, abs(swipeDistance) > 60 else { return }
            swipeFired = true
            let forward = swipeDistance < 0
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            if onMusic {
                music.control(forward ? .next : .previous)
            } else {
                let tabs = IslandTab.allCases.filter { $0 != .video || video.browser != nil }
                guard let index = tabs.firstIndex(of: activities.selectedTab) else { return }
                let next = (index + (forward ? 1 : -1) + tabs.count) % tabs.count
                activities.selectedTab = tabs[next]
            }
        } else if onMusic, abs(dy) > 0 {
            let precise = event.hasPreciseScrollingDeltas
            music.adjustVolume(by: (inverted ? -dy : dy) * (precise ? 0.3 : 4))
        }
    }

    @objc private func toggleMusicLiveActivity() {
        activities.musicLiveActivity.toggle()
        checkHover()
        rebuildMenu()
    }

    @objc private func togglePowerAlerts() {
        activities.powerAlertsEnabled.toggle()
        checkHover()
        rebuildMenu()
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, icon: String? = nil, checked: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = checked ? .on : .off
            if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        }
        func section(_ title: String) {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: title))
        }
        add("Ouvrir Hilo", #selector(previewIsland), icon: "capsule.portrait")
        add("Découvrir Hilo…", #selector(showWelcome), icon: "sparkles")
        add("Mode démo", #selector(toggleDemo), icon: "wand.and.stars", checked: music.demo)

        section("Encoche")
        add("Afficher au survol de l’encoche", #selector(toggleHover), icon: "cursorarrow.rays", checked: !suppressed)
        add("Activité musicale permanente", #selector(toggleMusicLiveActivity), icon: "waveform",
            checked: activities.musicLiveActivity)
        add("Animation de charge et batterie faible", #selector(togglePowerAlerts), icon: "bolt.fill",
            checked: activities.powerAlertsEnabled)

        section("Musique")
        add("Ouvrir Spotify", #selector(openSpotify), icon: "music.note")
        add("Reconnecter Spotify", #selector(retrySpotify), icon: "arrow.clockwise")
        add("Paroles synchronisées (LRCLIB)", #selector(toggleLyrics), icon: "quote.bubble", checked: music.lyricsEnabled)
        add("Mode musique plein écran", #selector(showStage), icon: "arrow.up.left.and.arrow.down.right")

        section("Vidéo")
        add("Vidéos de Chrome", #selector(toggleVideoChrome), icon: "globe", checked: video.browser == .chrome)
        add("Vidéos de Safari", #selector(toggleVideoSafari), icon: "safari", checked: video.browser == .safari)
        add("Mode vidéo plein écran", #selector(showVideoStage), icon: "play.rectangle")

        section("Veille et verrouillage")
        add("Plein écran après 2 min d’inactivité", #selector(toggleIdle), icon: "moon.stars", checked: idleEnabled)
        add("Média au verrouillage (essai)", #selector(toggleLockPresentation), icon: "lock.fill", checked: showCoverWhenLocked)
        add("Aperçu du verrouillage", #selector(previewLockComposition), icon: "eye")

        section("Activités")
        add("Ouvrir Horloge", #selector(openAppleClock), icon: "timer")
        add("Ouvrir Notes", #selector(openAppleNotes), icon: "note.text")
        add("Alertes depuis Raccourcis", #selector(toggleExternalNotices), icon: "bell", checked: activities.externalNoticesEnabled)
        add("Aperçus automatiques de Messages", #selector(toggleMessages), icon: "message", checked: activities.messagesEnabled)
        if activities.messagesEnabled, messagesAvailable == false {
            add("Ouvrir les réglages d’accès au disque…", #selector(openMessagesPrivacySettings), icon: "externaldrive")
        }
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quitter Hilo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menuItem.menu = menu
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
