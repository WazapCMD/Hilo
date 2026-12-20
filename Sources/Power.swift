import Foundation
import IOKit.ps

struct PowerState: Equatable {
    let level: Int
    let pluggedIn: Bool
    let charging: Bool

    /// Reads the internal battery. Returns nil on Macs without one.
    static func current() -> PowerState? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let capacity = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            let state = description[kIOPSPowerSourceStateKey] as? String
            return PowerState(level: Int((Double(capacity) / Double(maximum) * 100).rounded()),
                              pluggedIn: state == kIOPSACPowerValue,
                              charging: description[kIOPSIsChargingKey] as? Bool == true)
        }
        return nil
    }
}

struct PowerEvent: Equatable {
    enum Kind: Equatable { case pluggedIn, low }

    let kind: Kind
    let level: Int
    let expires: Date

    static let lowThreshold = 20

    /// Decides whether a change in power state deserves a live activity.
    static func transition(from old: PowerState?, to new: PowerState?, now: Date) -> PowerEvent? {
        guard let old, let new else { return nil }
        if new.pluggedIn, !old.pluggedIn {
            return PowerEvent(kind: .pluggedIn, level: new.level, expires: now.addingTimeInterval(3.6))
        }
        if !new.pluggedIn, old.level > lowThreshold, new.level <= lowThreshold {
            return PowerEvent(kind: .low, level: new.level, expires: now.addingTimeInterval(6))
        }
        return nil
    }
}
