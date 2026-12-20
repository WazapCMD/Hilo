import AppKit
import Combine
import Carbon.HIToolbox

// MARK: - Shelf: files dropped on the island

final class Shelf: ObservableObject {
    @Published private(set) var items: [URL] = []
    @Published var dropTargeted = false
    private let defaults: UserDefaults
    static let limit = 12

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = (defaults.stringArray(forKey: "hiloShelf") ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        let fresh = urls.filter { $0.isFileURL && !items.contains($0) }
        guard !fresh.isEmpty else { return }
        items = Array((items + fresh).suffix(Self.limit))
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items = []
        save()
    }

    func airDrop(_ urls: [URL]? = nil) {
        let targets = urls ?? items
        guard !targets.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate()
        service.perform(withItems: targets)
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    func open(_ url: URL) { NSWorkspace.shared.open(url) }

    private func save() { defaults.set(items.map(\.path), forKey: "hiloShelf") }
}

// MARK: - Appearance & preferences

final class Preferences: ObservableObject {
    enum Theme: String, CaseIterable, Identifiable {
        case glass, black, tinted
        var id: String { rawValue }
        var label: String {
            switch self {
            case .glass: "Verre liquide"
            case .black: "Noir pur"
            case .tinted: "Couleur"
            }
        }
    }

    enum Size: String, CaseIterable, Identifiable {
        case compact, standard, large
        var id: String { rawValue }
        var label: String {
            switch self {
            case .compact: "Compacte"
            case .standard: "Standard"
            case .large: "Grande"
            }
        }
        var width: CGFloat {
            switch self {
            case .compact: 420
            case .standard: 460
            case .large: 520
            }
        }
    }

    enum Shortcut: String, CaseIterable, Identifiable {
        case off, controlOptionH, optionSpace, commandShiftSpace
        var id: String { rawValue }
        var label: String {
            switch self {
            case .off: "Aucun"
            case .controlOptionH: "⌃⌥H"
            case .optionSpace: "⌥Espace"
            case .commandShiftSpace: "⇧⌘Espace"
            }
        }
        var key: (code: UInt32, modifiers: UInt32)? {
            switch self {
            case .off: nil
            case .controlOptionH: (UInt32(kVK_ANSI_H), UInt32(controlKey | optionKey))
            case .optionSpace: (UInt32(kVK_Space), UInt32(optionKey))
            case .commandShiftSpace: (UInt32(kVK_Space), UInt32(cmdKey | shiftKey))
            }
        }
    }

    private let defaults: UserDefaults

    @Published var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "hiloTheme") } }
    /// 0 = fully clear glass, 1 = very dark.
    @Published var depth: Double { didSet { defaults.set(depth, forKey: "hiloGlassDepth") } }
    @Published var tint: NSColor { didSet { defaults.set(tint.hexString, forKey: "hiloTint") } }
    @Published var size: Size { didSet { defaults.set(size.rawValue, forKey: "hiloSize") } }
    @Published var shortcut: Shortcut { didSet { defaults.set(shortcut.rawValue, forKey: "hiloShortcut") } }
    @Published var idleGlance: Bool { didSet { defaults.set(idleGlance, forKey: "hiloIdleGlance") } }
    @Published var autoUpdate: Bool { didSet { defaults.set(autoUpdate, forKey: "hiloAutoUpdate") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = Theme(rawValue: defaults.string(forKey: "hiloTheme") ?? "") ?? .glass
        depth = defaults.object(forKey: "hiloGlassDepth") as? Double ?? 0.15
        tint = NSColor(hex: defaults.string(forKey: "hiloTint") ?? "") ?? NSColor(srgbRed: 0.35, green: 0.25, blue: 0.75, alpha: 1)
        size = Size(rawValue: defaults.string(forKey: "hiloSize") ?? "") ?? .standard
        shortcut = Shortcut(rawValue: defaults.string(forKey: "hiloShortcut") ?? "") ?? .controlOptionH
        idleGlance = defaults.object(forKey: "hiloIdleGlance") as? Bool ?? false
        autoUpdate = defaults.object(forKey: "hiloAutoUpdate") as? Bool ?? true
    }
}

extension NSColor {
    var hexString: String {
        guard let color = usingColorSpace(.sRGB) else { return "" }
        return String(format: "%02X%02X%02X", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255))
    }

    convenience init?(hex: String) {
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Global keyboard shortcut (Carbon hot key: no Accessibility permission needed)

final class HotKey {
    private var reference: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { hotKey.action() }
            return noErr
        }, 1, &spec, context, &handler)
    }

    func register(_ shortcut: Preferences.Shortcut) {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
        guard let key = shortcut.key else { return }
        let id = EventHotKeyID(signature: OSType(0x48494C4F), id: 1) // "HILO"
        RegisterEventHotKey(key.code, key.modifiers, id, GetApplicationEventTarget(), 0, &reference)
    }
}
