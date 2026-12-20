import AppKit
import AudioToolbox
import Combine
import CoreAudio
import CoreMediaIO

/// System volume, display brightness, audio accessories and calls — everything the island reacts to on its own.
final class Devices: ObservableObject {
    struct Gauge: Equatable {
        enum Kind: Equatable { case volume, brightness }
        let kind: Kind
        let level: Double
        let muted: Bool
        let expires: Date

        var icon: String {
            switch kind {
            case .brightness: return level < 0.5 ? "sun.min.fill" : "sun.max.fill"
            case .volume:
                if muted || level < 0.01 { return "speaker.slash.fill" }
                return level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
            }
        }
    }

    struct Accessory: Equatable {
        let name: String
        var battery: [(label: String, level: Int)] = []
        let expires: Date

        var icon: String {
            let lower = name.lowercased()
            if lower.contains("max") { return "airpodsmax" }
            if lower.contains("pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            if lower.contains("beats") { return "beats.headphones" }
            return "headphones"
        }

        var lowestBattery: Int? { battery.filter { $0.label != "Boîtier" }.map(\.level).min() ?? battery.first?.level }

        static func == (lhs: Accessory, rhs: Accessory) -> Bool {
            lhs.name == rhs.name && lhs.expires == rhs.expires
                && lhs.battery.map(\.level) == rhs.battery.map(\.level)
        }
    }

    struct Call: Equatable {
        let app: String
        let microphone: Bool
        let camera: Bool
        let since: Date
    }

    @Published private(set) var gauge: Gauge?
    @Published private(set) var accessory: Accessory?
    @Published private(set) var call: Call?

    private let defaults: UserDefaults
    private var lastVolume: (level: Double, muted: Bool)?
    private var lastBrightness: Float?
    private var lastOutput: AudioDeviceID?
    private let brightnessReader = BrightnessReader()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var gaugesEnabled: Bool {
        get { defaults.object(forKey: "hiloGauges") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hiloGauges"); if !newValue { gauge = nil } }
    }

    var accessoriesEnabled: Bool {
        get { defaults.object(forKey: "hiloAccessories") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hiloAccessories"); if !newValue { accessory = nil } }
    }

    var callsEnabled: Bool {
        get { defaults.object(forKey: "hiloCalls") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "hiloCalls"); if !newValue { call = nil } }
    }

    // MARK: Fast poll (every 0.4 s)

    func pollFast(now: Date = Date()) {
        if let gauge, gauge.expires <= now { self.gauge = nil }
        if let accessory, accessory.expires <= now { self.accessory = nil }

        let output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        if let output, output != lastOutput {
            let first = lastOutput == nil
            lastOutput = output
            lastVolume = nil
            if !first, accessoriesEnabled, Self.isBluetooth(output), let name = Self.name(of: output) {
                accessory = Accessory(name: name, expires: now.addingTimeInterval(5))
                loadBattery(for: name)
            }
        }

        if let output, let level = Self.volume(of: output) {
            let muted = Self.muted(output)
            if let last = lastVolume, abs(last.level - level) > 0.004 || last.muted != muted, gaugesEnabled {
                gauge = Gauge(kind: .volume, level: level, muted: muted, expires: now.addingTimeInterval(1.6))
            }
            lastVolume = (level, muted)
        }

        if let brightness = brightnessReader.read() {
            if let last = lastBrightness, abs(last - brightness) >= 0.03, gaugesEnabled {
                gauge = Gauge(kind: .brightness, level: Double(brightness), muted: false, expires: now.addingTimeInterval(1.6))
            }
            lastBrightness = brightness
        }
    }

    // MARK: Slow poll (every 2 s)

    func pollCalls(now: Date = Date()) {
        guard callsEnabled else { return }
        let microphone = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice).map(Self.isRunningSomewhere) ?? false
        let camera = Self.cameraInUse()
        guard microphone || camera else {
            if call != nil { call = nil }
            return
        }
        let app = Self.callApp()
        let since = call?.since ?? now
        let next = Call(app: app, microphone: microphone, camera: camera, since: since)
        if call != next { call = next }
    }

    func dismissAccessory() { accessory = nil }

    // MARK: Battery of Bluetooth audio accessories

    private func loadBattery(for name: String) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            task.arguments = ["SPBluetoothDataType", "-json", "-detailLevel", "basic"]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            guard (try? task.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            let levels = Self.batteryLevels(in: data, device: name)
            guard !levels.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, var current = self.accessory, current.name == name else { return }
                current.battery = levels
                self.accessory = Accessory(name: current.name, battery: levels,
                                           expires: max(current.expires, Date().addingTimeInterval(4)))
            }
        }
    }

    static func batteryLevels(in data: Data, device: String) -> [(label: String, level: Int)] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let controllers = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        for controller in controllers {
            for key in ["device_connected", "device_title"] {
                guard let devices = controller[key] as? [[String: Any]] else { continue }
                for entry in devices {
                    for (deviceName, value) in entry where deviceName == device {
                        guard let info = value as? [String: Any] else { continue }
                        let fields = [("device_batteryLevelLeft", "Gauche"), ("device_batteryLevelRight", "Droite"),
                                      ("device_batteryLevelCase", "Boîtier"), ("device_batteryLevelMain", "Batterie")]
                        return fields.compactMap { field, label in
                            guard let text = info[field] as? String,
                                  let level = Int(text.filter(\.isNumber)) else { return nil }
                            return (label, level)
                        }
                    }
                }
            }
        }
        return []
    }

    // MARK: Core Audio helpers

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var where_ = address(selector)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &where_, 0, nil, &size, &device) == noErr,
              device != 0 else { return nil }
        return device
    }

    private static func volume(of device: AudioDeviceID) -> Double? {
        var where_ = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &where_) else { return nil }
        var value = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }

    private static func muted(_ device: AudioDeviceID) -> Bool {
        var where_ = address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &where_) else { return false }
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func isRunningSomewhere(_ device: AudioDeviceID) -> Bool {
        var where_ = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &value) == noErr && value != 0
    }

    private static func isBluetooth(_ device: AudioDeviceID) -> Bool {
        var where_ = address(kAudioDevicePropertyTransportType)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &value) == noErr else { return false }
        return value == kAudioDeviceTransportTypeBluetooth || value == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func name(of device: AudioDeviceID) -> String? {
        var where_ = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &where_, 0, nil, &size, &name) == noErr,
              let value = name?.takeRetainedValue() else { return nil }
        return value as String
    }

    // MARK: Camera (Core Media IO)

    private static func cameraInUse() -> Bool {
        var where_ = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                               mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                               mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size = UInt32(0)
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &where_, 0, nil, &size) == noErr,
              size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used = UInt32(0)
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &where_, 0, nil, size, &used, &devices) == noErr
        else { return false }
        for device in devices {
            var running = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                                    mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                                    mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            var value = UInt32(0)
            var read = UInt32(0)
            if CMIOObjectGetPropertyData(device, &running, 0, nil, UInt32(MemoryLayout<UInt32>.size), &read, &value) == noErr,
               value != 0 { return true }
        }
        return false
    }

    private static let callApps: [(String, String)] = [
        ("com.apple.FaceTime", "FaceTime"), ("us.zoom.xos", "Zoom"), ("com.microsoft.teams2", "Teams"),
        ("com.microsoft.teams", "Teams"), ("com.hnc.Discord", "Discord"), ("net.whatsapp.WhatsApp", "WhatsApp"),
        ("com.tinyspeck.slackmacgap", "Slack"), ("com.cisco.webexmeetingsapp", "Webex"), ("com.skype.skype", "Skype")
    ]

    private static func callApp() -> String {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let match = callApps.first(where: { $0.0 == front }) { return match.1 }
        for (bundle, name) in callApps where !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty {
            return name
        }
        return "Appel"
    }
}

/// Reads the built-in display's brightness through DisplayServices, when the Mac exposes it.
private final class BrightnessReader {
    private typealias Getter = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private let getter: Getter?

    init() {
        let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
        getter = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Getter.self) }
    }

    func read() -> Float? {
        guard let getter else { return nil }
        let display = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            .flatMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber }?.uint32Value
            ?? CGMainDisplayID()
        var value: Float = 0
        guard getter(display, &value) == 0, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }
}
