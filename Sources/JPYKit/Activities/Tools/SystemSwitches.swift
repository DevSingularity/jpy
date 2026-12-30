import Foundation

/// The same switch as Appearance in System Settings. Going through System Events instead would ask for a permission.
@MainActor
final class DarkAppearance: SwitchAccess {
    private typealias Get = @convention(c) () -> Int32
    private typealias Set = @convention(c) (Int32) -> Void
    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let get = library.flatMap { dlsym($0, "SLSGetAppearanceThemeLegacy") }.map { unsafeBitCast($0, to: Get.self) }
    private static let set = library.flatMap { dlsym($0, "SLSSetAppearanceThemeLegacy") }.map { unsafeBitCast($0, to: Set.self) }
    private static let changed = Notification.Name("AppleInterfaceThemeChangedNotification")

    private var observer: (any NSObjectProtocol)?

    nonisolated init() {}

    var isOn: Bool? { Self.set == nil ? nil : Self.get.map { $0() == 1 } }
    func set(_ isOn: Bool) { Self.set?(isOn ? 1 : 0) }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stopListening()
        observer = DistributedNotificationCenter.default().addObserver(forName: Self.changed, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { onChange() }
        }
    }

    func stopListening() {
        observer.map(DistributedNotificationCenter.default().removeObserver)
        observer = nil
    }
}

/// "Show items on desktop" in System Settings, which has a value of its own for Stage Manager. The files stay where they are.
@MainActor
final class HiddenDesktopIcons: SwitchAccess {
    private static let owner = "com.apple.WindowManager" as CFString

    /// A company can fix it with a profile, and writing it would do nothing.
    private nonisolated let isManaged: @MainActor @Sendable (CFString) -> Bool

    nonisolated init(isManaged: @escaping @MainActor @Sendable (CFString) -> Bool = { CFPreferencesAppValueIsForced($0, "com.apple.WindowManager" as CFString) }) {
        self.isManaged = isManaged
    }

    static func key(stageManager: Bool) -> String { stageManager ? "HideDesktop" : "StandardHideDesktopIcons" }

    private var key: CFString { Self.key(stageManager: Self.read("GloballyEnabled" as CFString)) as CFString }
    private static func read(_ key: CFString) -> Bool { CFPreferencesGetAppBooleanValue(key, owner, nil) }

    var isOn: Bool? {
        CFPreferencesAppSynchronize(Self.owner)
        return isManaged(key) ? nil : Self.read(key)
    }

    func set(_ isOn: Bool) {
        CFPreferencesSetAppValue(key, isOn as CFBoolean, Self.owner)
        CFPreferencesAppSynchronize(Self.owner)
    }

    /// Nothing announces a change, and people make it here. Opening the panel reads it again.
    func listen(_ onChange: @escaping @MainActor () -> Void) {}
    func stopListening() {}
}
