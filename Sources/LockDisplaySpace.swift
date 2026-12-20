import AppKit
import Darwin
import OSLog

/// Attaches only the app's display panel to a temporary window-server space.
/// The window-server ABI follows Glance and Lakr233/SkyLightWindow.
final class LockDisplaySpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CreateSpace = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias SetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AttachWindow = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private typealias DetachWindow = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private let library: UnsafeMutableRawPointer
    private let connection: Int32
    private let space: Int32
    private let absoluteLevel: Int32
    private let attachWindow: AttachWindow
    private let detachWindow: DetachWindow

    init?(absoluteLevel: Int32) {
        let path = "/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight"
        guard let library = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { return nil }

        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = dlsym(library, name) else { return nil }
            return unsafeBitCast(symbol, to: type)
        }

        guard let mainConnection = resolve("SLSMainConnectionID", as: MainConnection.self),
              let create = resolve("SLSSpaceCreate", as: CreateSpace.self),
              let level = resolve("SLSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = resolve("SLSShowSpaces", as: ShowSpaces.self),
              let attach = resolve("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AttachWindow.self),
              let detach = resolve("SLSRemoveWindowsFromSpaces", as: DetachWindow.self) else {
            dlclose(library)
            return nil
        }

        let connection = mainConnection()
        let space = create(connection, 1, 0)
        guard space > 0, level(connection, space, absoluteLevel) == 0,
              show(connection, [NSNumber(value: space)] as CFArray) == 0 else {
            dlclose(library)
            return nil
        }

        self.library = library
        self.connection = connection
        self.space = space
        self.absoluteLevel = absoluteLevel
        self.attachWindow = attach
        self.detachWindow = detach
    }

    deinit { dlclose(library) }

    func attach(_ window: NSPanel) -> Bool {
        guard window.windowNumber > 0 else { return false }
        let status = attachWindow(connection, space, [NSNumber(value: window.windowNumber)] as CFArray, 7)
        Logger(subsystem: "fr.nael.ilot", category: "verrouillage").notice("SkyLight attach niveau \(self.absoluteLevel) : \(status)")
        return status == 0
    }

    func detach(_ window: NSPanel) {
        guard window.windowNumber > 0 else { return }
        let status = detachWindow(connection, [NSNumber(value: window.windowNumber)] as CFArray,
                                  [NSNumber(value: space)] as CFArray)
        Logger(subsystem: "fr.nael.ilot", category: "verrouillage").notice("SkyLight detach niveau \(self.absoluteLevel) : \(status)")
    }
}
