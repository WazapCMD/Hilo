import AppKit
import Combine
import SwiftUI
import ApplicationServices
import UserNotifications

final class Overlay: NSPanel {
    var escape: (() -> Void)?
    /// Handles a key press while the overlay is key. Returns true when the key was used.
    var keys: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { escape != nil || keys != nil }

    override func cancelOperation(_ sender: Any?) { escape?() }

    override func keyDown(with event: NSEvent) {
        if keys?(event) != true { super.keyDown(with: event) }
    }
}

final class Controller: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private let music = Music()
    private let video = BrowserVideo()
    private let activities = Activities(defaults: Showcase.store)
    private let devices = Devices(defaults: Showcase.store)
    private let shelf = Shelf(defaults: Showcase.store)
    private let agenda = Agenda(defaults: Showcase.store)
    private let weather = Weather(defaults: Showcase.store)
    private let updater = Updater()
    private let prefs = Preferences(defaults: Showcase.store)
    private let stats = ListeningStats(defaults: Showcase.store)
    private var showcaseWindow: NSWindow?
    private var hotKey: HotKey?
    private var settingsWindow: NSWindow?
    private var hubUpdates: [AnyCancellable] = []
    private var slowTicks = 0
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
    private var stageKeyAt = Date.distantPast
    private var pausedFromStage = false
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
        if let flag = CommandLine.arguments.firstIndex(of: "--permissions-report"),
           CommandLine.arguments.indices.contains(flag + 1) {
            // Launched with `open -n … --args --permissions-report <file>` so macOS attributes the checks to Hilo.
            try? (Permission.report() + "\nvideo: " + BrowserVideo.diagnose(.chrome)).write(toFile: CommandLine.arguments[flag + 1], atomically: true, encoding: .utf8)
            exit(0)
        }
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
        UNUserNotificationCenter.current().delegate = self
        activities.updatePower(PowerState.current())
        let changes: [AnyPublisher<Void, Never>] = [
            devices.objectWillChange.eraseToAnyPublisher(), agenda.objectWillChange.eraseToAnyPublisher(),
            updater.objectWillChange.eraseToAnyPublisher(), prefs.objectWillChange.eraseToAnyPublisher(),
            shelf.objectWillChange.eraseToAnyPublisher(), weather.objectWillChange.eraseToAnyPublisher()
        ]
        hubUpdates = changes.map { publisher in
            publisher.sink { [weak self] in DispatchQueue.main.async { self?.checkHover() } }
        }
        hubUpdates.append(updater.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async { self?.rebuildMenu() }
        })
        hubUpdates.append(updater.$state.sink { [weak self] state in
            guard case .available(let release) = state else { return }
            DispatchQueue.main.async { self?.notifyUpdate(release) }
        })
        hotKey = HotKey { [weak self] in self?.hotKeyPressed() }
        hotKey?.register(prefs.shortcut)
        weather.refresh()
        agenda.refresh()
        if let version = Updater.consumeUpdateNote() {
            activities.announce("Hilo a été mis à jour en \(version)")
            previewUntil = Date().addingTimeInterval(5)
        }
        if CommandLine.arguments.contains("--update-now") {
            // Unattended update, used to test the updater end to end.
            var started = false
            hubUpdates.append(updater.$state.sink { [weak self] state in
                guard !started, case .available = state else { return }
                started = true
                DispatchQueue.main.async { self?.updater.install() }
            })
            updater.check()
        } else if prefs.autoUpdate {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.updater.checkIfDue(interval: 0) }
        }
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
        workspace.addObserver(self, selector: #selector(frontAppChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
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
        if CommandLine.arguments.contains("--settings") { showSettings() }
        let previewFlags = ["--demo", "--expanded", "--stage", "--lock-preview"]
        if Showcase.active {
            runShowcase()
        } else if CommandLine.arguments.contains("--welcome") ||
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
            if self.sessionActive, !self.locked { self.devices.pollCalls() }
            self.slowTicks += 1
            if self.slowTicks % 15 == 0 { self.agenda.refresh() }
            self.weather.refresh()
            if self.prefs.autoUpdate { self.updater.checkIfDue() }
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
            self?.tickFast()
        }
        let hover = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.checkPointerChange() }
        hover.tolerance = 0.015
        RunLoop.main.add(hover, forMode: .common)
        hoverTimer = hover
    }

    func applicationWillTerminate(_ notification: Notification) {
        stats.flush()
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

    private var menuEdge: (pid: pid_t, end: CGFloat?, at: Date)?

    /// Another app came to the front: its menus may reach the notch, re-place the closed island.
    @objc private func frontAppChanged() {
        menuEdge = nil
        checkHover()
    }

    /// Where the front app's menus end on screen, read through Accessibility and cached a few
    /// seconds. Without Accessibility, assume they reach the notch so nothing is ever hidden.
    private func frontMenusEnd() -> CGFloat? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let now = Date()
        if let edge = menuEdge, edge.pid == app.processIdentifier, now.timeIntervalSince(edge.at) < 3 { return edge.end }
        var end: CGFloat?
        if !AXIsProcessTrusted() {
            end = .greatestFiniteMagnitude
        } else {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var bar: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXMenuBarAttribute as CFString, &bar) == .success,
               let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() {
                var children: CFTypeRef?
                AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
                for item in (children as? [AXUIElement]) ?? [] {
                    var position: CFTypeRef?
                    var size: CFTypeRef?
                    guard AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &position) == .success,
                          AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size) == .success,
                          let position, let size else { continue }
                    var origin = CGPoint.zero
                    var extent = CGSize.zero
                    AXValueGetValue(position as! AXValue, .cgPoint, &origin)
                    AXValueGetValue(size as! AXValue, .cgSize, &extent)
                    end = max(end ?? 0, origin.x + extent.width)
                }
            }
        }
        menuEdge = (app.processIdentifier, end, now)
        return end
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
                                  notch: screen.safeAreaInsets.top, housingWidth: housingWidth, width: prefs.size.width)
        let currentFrame = islandTargetFrame ?? layout.compact
        let overPanel = islandShown && currentFrame.insetBy(dx: -4, dy: -5).contains(location)
        let inside = layout.trigger.contains(location) || overPanel
        if inside || pointerWasInside { lastOverIsland = now }
        pointerWasInside = inside
        let graceEnds = lastOverIsland.addingTimeInterval(0.18)
        let expanded = inside || previewing || now < graceEnds || shelf.dropTargeted
        if !inside {
            if previewing { nextHoverCheck = previewUntil }
            if now < graceEnds { nextHoverCheck = min(nextHoverCheck, graceEnds) }
        }
        let glance = Glance.current(activities: activities, music: music, video: video, devices: devices,
                                    agenda: agenda, updater: updater, prefs: prefs, now: now)
        guard expanded || glance != .none else {
            setIslandVisible(false)
            return
        }
        if shelf.dropTargeted {
            if activities.selectedTab != .shelf { activities.selectedTab = .shelf }
        } else if expanded, activities.compact {
            // Opening the island lands on whatever the compact view was showing.
            switch glance {
            case .clock, .quickTimer: activities.selectedTab = .clocks
            case .event: activities.selectedTab = .today
            case .update: activities.selectedTab = .notices
            case .music: activities.selectedTab = .music
            case .video: activities.selectedTab = .video
            default: break
            }
        }
        if activities.selectedTab == .video, video.browser == nil { activities.selectedTab = .music }
        if activities.compact == expanded { activities.compact = !expanded }
        let depth: CGFloat
        switch activities.selectedTab {
        case .music: depth = music.track == nil ? 130 : 194
        case .video: depth = video.current == nil ? 146 : video.playbackError ? 196 : 166
        case .clocks:
            depth = (activities.quickTimer != nil ? 126 : activities.clock == nil ? 170 : 126) + (activities.clockCommandFailed ? 24 : 0)
        case .notes: depth = activities.notePreview.isEmpty ? 140 : 150
        case .notices:
            if updater.available != nil || updater.busy { depth = 160 }
            else { depth = activities.notice == nil ? 112 : 138 }
        case .today:
            depth = agenda.enabled && agenda.events.count >= 2 ? 72 + CGFloat(min(3, agenda.events.count)) * 37 : 152
        case .shelf:
            if shelf.clipboardEnabled, shelf.mode == .clipboard {
                depth = shelf.clips.isEmpty ? 156 : 124 + CGFloat(min(ClipboardList.visible, shelf.clips.count)) * 29
            } else {
                depth = (shelf.items.isEmpty ? 150 : 170) + (shelf.clipboardEnabled ? 30 : 0)
            }
        }
        // Give each side of the notch enough room for what the compact activity shows.
        let placement = layout.compact(extra: glance.extraWidth, menusEnd: expanded ? nil : frontMenusEnd())
        if !expanded, activities.compactShifted != placement.shifted { activities.compactShifted = placement.shifted }
        let frame = expanded ? layout.expanded(depth: depth) : placement.frame

        if island == nil {
            let overlay = panel(level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1))
            overlay.title = "Hilo — Encoche"
            let content = IslandView(
                music: music, activities: activities, video: video, devices: devices, shelf: shelf, agenda: agenda,
                weather: weather, updater: updater, prefs: prefs, notchHeight: layout.band, hasNotch: layout.hasNotch,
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
                showVideoStage: { [weak self] in self?.showVideoStage() },
                openSettings: { [weak self] in self?.showSettings() }
            )
            let view = NSHostingView(rootView: content)
            view.sizingOptions = []
            // The glass is drawn by the view, clipped to its outline, so the closed island can keep
            // square top corners against the screen edge like the camera notch.
            overlay.contentView = view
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
        // A switch left on for an older signature of Hilo blocks the prompt: clear it first.
        if !AXIsProcessTrusted() { Permission.accessibility.reset() }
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

    private func lockKey(_ key: UInt16) {
        if let url = lockedVideoURL {
            if key == 49 { video.togglePlayback(pinnedTo: url) }
            return
        }
        switch key {
        case 49: music.control(.toggle)
        case 123: music.control(.previous)
        case 124: music.control(.next)
        default: break
        }
    }

    private func updateLockPresentation() {
        guard showCoverWhenLocked else {
            lockPresentation.remove()
            return
        }
        let session = locked ? CGSessionCopyCurrentDictionary() as? [String: Any] : nil
        let activeLock = session?["CGSSessionScreenIsLocked"] as? Bool == true
        if lockPresentation.onKey == nil { lockPresentation.onKey = { [weak self] key in self?.lockKey(key) } }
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
        let player = music.track?.source ?? Player.allCases.first { $0.isRunning } ?? Player.allCases.first { $0.isInstalled } ?? .spotify
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: player.bundleID) {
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
        overlay.keys = { [weak self] event in self?.handleStageKey(event) ?? false }
        pausedFromStage = false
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
        overlay.makeKey()
    }

    private func closeStage() {
        guard let stage else { return }
        stage.orderOut(nil)
        lockPreview = false
        self.stage = nil
        automaticStage = false
        stageVideoURL = nil
        pausedFromStage = false
        lastDismissal = Date()
        checkHover()
    }

    /// Space plays or pauses, arrows change track. In the automatic stage (the screen saver)
    /// any other key wakes the Mac like a normal screen saver.
    private func handleStageKey(_ event: NSEvent) -> Bool {
        let automatic = automaticStage
        switch event.keyCode {
        case 49:
            stageKeyAt = Date()
            if let url = stageVideoURL {
                pausedFromStage = video.current?.playing == true
                video.togglePlayback(pinnedTo: url)
            } else {
                pausedFromStage = music.track?.playing == true
                music.control(.toggle)
            }
            return true
        case 123 where stageVideoURL == nil:
            stageKeyAt = Date()
            music.control(.previous)
            return true
        case 124 where stageVideoURL == nil:
            stageKeyAt = Date()
            music.control(.next)
            return true
        case 53:
            closeStage()
            return true
        default:
            if automatic { closeStage() }
            return automatic
        }
    }

    private func checkIdle() {
        guard sessionActive, displayAwake, !locked else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        let browserInFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == video.browser?.rawValue
        if automaticStage {
            let playing = stageVideoURL.map { video.hasRecentPlayback(for: $0) } ?? (music.track?.playing == true)
            let sinceKey = Date().timeIntervalSince(stageKeyAt)
            // The last input was a key Hilo handled (space, arrows): stay in the screen saver.
            let onlyStageKeys = sinceKey - idle < 1.0
            let keptPaused = pausedFromStage && sinceKey < 600
            if (idle < 120 && !onlyStageKeys) || (!playing && !keptPaused) || (stageVideoURL != nil && browserInFront) {
                closeStage()
            }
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

    private func tickFast() {
        stats.observe(music.demo ? nil : music.track)
        guard sessionActive, displayAwake, !locked else { return }
        devices.pollFast()
        shelf.pollClipboard()
        if activities.finishQuickTimerIfDue() {
            NSSound(named: "Glass")?.play()
            previewUntil = Date().addingTimeInterval(6)
            checkHover()
        }
    }

    private func hotKeyPressed() {
        guard sessionActive, !locked else { return }
        if islandShown, !activities.compact {
            previewUntil = .distantPast
            lastOverIsland = .distantPast
            checkHover()
        } else {
            if stage != nil { closeStage() }
            suppressed = false
            previewUntil = Date().addingTimeInterval(6)
            checkHover()
        }
    }

    @objc private func showSettings() {
        if let settingsWindow, settingsWindow.isVisible {
            NSApp.activate()
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }
        let view = SettingsView(
            prefs: prefs, music: music, video: video, activities: activities, devices: devices,
            agenda: agenda, weather: weather, updater: updater, shelf: shelf, stats: stats,
            changed: { [weak self] in
                guard let self else { return }
                self.hotKey?.register(self.prefs.shortcut)
                self.islandTargetFrame = nil
                self.checkHover()
                self.rebuildMenu()
            },
            chooseBrowser: { [weak self] choice in
                guard let self else { return }
                if let choice { if self.video.browser != choice { self.toggleVideo(choice) } }
                else if let current = self.video.browser { self.toggleVideo(current) }
            },
            toggleMessages: { [weak self] in self?.toggleMessages() }
        )
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Réglages de Hilo"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.setContentSize(NSSize(width: 680, height: 480))
        window.center()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Tells the user once per version, through Notification Center, that an update is ready.
    private func notifyUpdate(_ release: Updater.Release) {
        let key = "hiloNotifiedVersion"
        guard !CommandLine.arguments.contains("--update-now"),
              UserDefaults.standard.string(forKey: key) != release.version else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Hilo \(release.version) est disponible"
            content.body = release.notes.isEmpty
                ? "Clique pour mettre à jour."
                : release.notes.components(separatedBy: "\n").prefix(2).joined(separator: " · ") + "\nClique pour mettre à jour."
            content.sound = .default
            content.categoryIdentifier = "hilo.update"
            let request = UNNotificationRequest(identifier: "hilo.update", content: content, trigger: nil)
            center.add(request) { error in
                guard error == nil else { return }
                DispatchQueue.main.async { UserDefaults.standard.set(release.version, forKey: key) }
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if response.notification.request.identifier == "hilo.update" {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.updater.available != nil else { return }
                self.installUpdate()
            }
        }
        completionHandler()
    }

    @objc private func installUpdate() {
        activities.selectedTab = .notices
        previewIsland()
        updater.install()
    }

    @objc private func checkForUpdates() {
        updater.check(announce: true)
        activities.selectedTab = .notices
        previewIsland()
    }

    @objc private func reportBug() {
        NSWorkspace.shared.open(BugReport.url())
    }

    @objc private func toggleLoginItem() {
        if let message = LoginItem.set(!LoginItem.enabled) {
            activities.announce(message)
            activities.selectedTab = .notices
            previewIsland()
        }
        rebuildMenu()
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
            let item = menu.addItem(withTitle: NSLocalizedString(title, comment: ""), action: action, keyEquivalent: "")
            item.target = self
            item.state = checked ? .on : .off
            if let icon { item.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
        }
        func section(_ title: String) {
            menu.addItem(.separator())
            menu.addItem(.sectionHeader(title: NSLocalizedString(title, comment: "")))
        }
        add("Ouvrir Hilo", #selector(previewIsland), icon: "capsule.portrait")
        let settings = menu.addItem(withTitle: NSLocalizedString("Réglages…", comment: ""), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        settings.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        if let release = updater.available {
            add("Installer Hilo \(release.version)…", #selector(installUpdate), icon: "sparkles")
        } else {
            add("Rechercher les mises à jour…", #selector(checkForUpdates), icon: "arrow.down.circle")
        }

        section("Affichage")
        add("Afficher au survol de l’encoche", #selector(toggleHover), icon: "cursorarrow.rays", checked: !suppressed)
        add("Mode musique plein écran", #selector(showStage), icon: "arrow.up.left.and.arrow.down.right")
        add("Mode vidéo plein écran", #selector(showVideoStage), icon: "play.rectangle")
        add("Plein écran après 2 min d’inactivité", #selector(toggleIdle), icon: "moon.stars", checked: idleEnabled)
        add("Média au verrouillage (essai)", #selector(toggleLockPresentation), icon: "lock.fill", checked: showCoverWhenLocked)

        section("Raccourcis")
        add("Ouvrir le lecteur", #selector(openSpotify), icon: "music.note")
        add("Ouvrir Horloge", #selector(openAppleClock), icon: "timer")
        add("Ouvrir Notes", #selector(openAppleNotes), icon: "note.text")
        if activities.messagesEnabled, messagesAvailable == false {
            add("Ouvrir les réglages d’accès au disque…", #selector(openMessagesPrivacySettings), icon: "externaldrive")
        }

        section("Découvrir")
        add("Mode démo", #selector(toggleDemo), icon: "wand.and.stars", checked: music.demo)
        add("Découvrir Hilo…", #selector(showWelcome), icon: "sparkles.rectangle.stack")
        add("Signaler un problème…", #selector(reportBug), icon: "ladybug")
        menu.addItem(.separator())
        add("Ouvrir Hilo au démarrage", #selector(toggleLoginItem), icon: "power", checked: LoginItem.enabled)
        let quit = menu.addItem(withTitle: NSLocalizedString("Quitter Hilo", comment: ""), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menuItem.menu = menu
    }
}

// MARK: - Showcase (website video)

extension Controller {
    fileprivate func runShowcase() {
        guard let screen else { return }
        music.setDemo(true)
        shelf.add(Showcase.files)
        for clip in Showcase.clips.reversed() { shelf.ingest(clip) }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.isOpaque = true
        window.contentView = NSHostingView(rootView: ShowcaseDesktop(menuHeight: max(24, screen.safeAreaInsets.top), notchWidth: 200))
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        showcaseWindow = window
        // Keep the pointer out of the film.
        CGWarpMouseCursorPosition(CGPoint(x: screen.frame.width - 1, y: screen.frame.height - 1))
        NSApp.activate()
        CGDisplayHideCursor(CGMainDisplayID())
        let expand: (IslandTab) -> Void = { [weak self] tab in
            guard let self else { return }
            self.activities.selectedTab = tab
            self.previewUntil = .distantFuture
            self.suppressed = false
            self.checkHover()
        }
        let collapse: () -> Void = { [weak self] in
            self?.previewUntil = .distantPast
            self?.lastOverIsland = .distantPast
            self?.checkHover()
        }
        let steps: [(TimeInterval, () -> Void)] = [
            (3.5, { expand(.music) }),
            (10.0, { [weak self] in self?.activities.startQuickTimer(minutes: 25); expand(.clocks) }),
            (14.5, { [weak self] in self?.shelf.mode = .files; expand(.shelf) }),
            (19.0, { [weak self] in self?.shelf.mode = .clipboard; self?.checkHover() }),
            (24.0, { collapse() }),
            (27.5, { [weak self] in self?.activities.cancelQuickTimer(); self?.checkHover() }),
            (31.0, { [weak self] in self?.showStage() }),
            (42.0, { [weak self] in self?.closeStage(); collapse() }),
            (45.0, { NSApp.terminate(nil) })
        ]
        for (delay, step) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: step)
        }
    }
}

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
