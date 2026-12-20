import AppKit
import IOKit.pwr_mgt
import OSLog

/// Holds the display only for a visible, playing lock scene. A real user or
/// system sleep is left alone, and no energy preferences are persisted.
final class DisplayWake {
    private var assertion: IOPMAssertionID?
    private var activity: IOPMAssertionID = 0
    private var nextPulse: TimeInterval = 0
    private let log = Logger(subsystem: "fr.nael.ilot", category: "verrouillage")

    static func hasRecentPlayback(_ track: Track, now: Date = Date()) -> Bool {
        track.playing && now.timeIntervalSince(track.measured) < 10
    }

    func update(playing: Bool, display: CGDirectDisplayID) {
        guard playing, CGDisplayIsAsleep(display) == 0 else {
            release()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= nextPulse else { return }
        nextPulse = now + 3
        let reason = "Hilo — lecture au verrouillage" as CFString
        if assertion == nil {
            var id: IOPMAssertionID = 0
            let status = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                                     IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id)
            if status == kIOReturnSuccess { assertion = id }
            log.notice("Maintien de l’écran : \(status)")
        }
        // Some Macs dim the lock screen on a shorter timer than the usual
        // idle-display timeout. Refresh the display-only activity lease.
        let status = IOPMAssertionDeclareUserActivity(reason, kIOPMUserActiveLocal, &activity)
        if status != kIOReturnSuccess { log.debug("Activité écran : \(status)") }
    }

    func release() {
        if let assertion {
            IOPMAssertionRelease(assertion)
            self.assertion = nil
            log.notice("Maintien de l’écran relâché")
        }
        if activity != 0 {
            IOPMAssertionRelease(activity)
            activity = 0
        }
        nextPulse = 0
    }
}
