import AppKit
import ApplicationServices
import CoreLocation
import EventKit

/// What macOS actually grants Hilo, read live each time (never cached), with a way to ask again or repair.
enum Permission: String, CaseIterable, Identifiable {
    case calendar, location, accessibility, notes, chrome, safari, spotify, music

    enum Status: Equatable {
        case granted, denied, notAsked
        /// The app to control is not open, so macOS cannot say yet.
        case appClosed
        case notInstalled
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calendar: "Calendriers"
        case .location: "Position (météo)"
        case .accessibility: "Accessibilité (chronomètre)"
        case .notes: "Notes"
        case .chrome: "Google Chrome (vidéos)"
        case .safari: "Safari (vidéos)"
        case .spotify: "Spotify"
        case .music: "Musique"
        }
    }

    var icon: String {
        switch self {
        case .calendar: "calendar"
        case .location: "location.fill"
        case .accessibility: "stopwatch"
        case .notes: "note.text"
        case .chrome, .safari: "play.rectangle.fill"
        case .spotify, .music: "music.note"
        }
    }

    /// Apps controlled with Apple Events.
    var target: String? {
        switch self {
        case .notes: "com.apple.Notes"
        case .chrome: "com.google.Chrome"
        case .safari: "com.apple.Safari"
        case .spotify: "com.spotify.client"
        case .music: "com.apple.Music"
        default: nil
        }
    }

    /// The tccutil service name, used to clear a stale decision.
    var service: String {
        switch self {
        case .calendar: "Calendar"
        case .location: "Location"
        case .accessibility: "Accessibility"
        default: "AppleEvents"
        }
    }

    var settingsURL: URL {
        let anchor: String
        switch self {
        case .calendar: anchor = "Privacy_Calendars"
        case .location: anchor = "Privacy_LocationServices"
        case .accessibility: anchor = "Privacy_Accessibility"
        default: anchor = "Privacy_Automation"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }

    var status: Status {
        switch self {
        case .calendar:
            switch EKEventStore.authorizationStatus(for: .event) {
            case .fullAccess: return .granted
            case .notDetermined: return .notAsked
            default: return .denied
            }
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .authorized, .authorizedAlways: return CLLocationManager.locationServicesEnabled() ? .granted : .denied
            case .notDetermined: return .notAsked
            default: return .denied
            }
        case .accessibility:
            return AXIsProcessTrusted() ? .granted : .denied
        default:
            return automationStatus(ask: false)
        }
    }

    /// Apple Events permission without sending anything to the app.
    func automationStatus(ask: Bool) -> Status {
        guard let target else { return .notInstalled }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) != nil else { return .notInstalled }
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: target).isEmpty else { return .appClosed }
        var address = AEAddressDesc()
        let bytes = Array(target.utf8)
        guard AECreateDesc(DescType(typeApplicationBundleID), bytes, bytes.count, &address) == noErr else { return .denied }
        defer { AEDisposeDesc(&address) }
        let result = AEDeterminePermissionToAutomateTarget(&address, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        switch result {
        case noErr: return .granted
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        case OSStatus(procNotFound): return .appClosed
        default: return .denied
        }
    }

    /// Shows the macOS prompt when it can, else opens the right System Settings pane.
    func request() {
        switch self {
        case .calendar:
            if status == .notAsked {
                EKEventStore().requestFullAccessToEvents { _, _ in }
            } else {
                NSWorkspace.shared.open(settingsURL)
            }
        case .location:
            NSWorkspace.shared.open(settingsURL)
        case .accessibility:
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            if !AXIsProcessTrustedWithOptions([key: true] as CFDictionary) { NSWorkspace.shared.open(settingsURL) }
        default:
            guard let target else { return }
            if NSRunningApplication.runningApplications(withBundleIdentifier: target).isEmpty,
               let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: target) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1.5) {
                if self.automationStatus(ask: true) == .denied {
                    DispatchQueue.main.async { NSWorkspace.shared.open(self.settingsURL) }
                }
            }
        }
    }

    /// Clears macOS's stored decision for Hilo. Fixes a switch that shows "on" in System Settings
    /// while macOS still refuses: the entry was recorded for an older signature of Hilo.
    @discardableResult
    func reset(bundleID: String = Bundle.main.bundleIdentifier ?? "fr.nael.ilot") -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", service, bundleID]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// One line per permission, for bug reports and `--permissions-report`.
    static func report() -> String {
        allCases.map { "\($0.rawValue): \($0.status)" }.joined(separator: "\n")
    }
}
