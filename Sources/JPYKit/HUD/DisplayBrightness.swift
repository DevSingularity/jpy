import AppKit

@MainActor
final class DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private typealias Register = @convention(c) (CGDirectDisplayID, UInt32, CFNotificationCallback) -> Int32
    private typealias Unregister = @convention(c) (CGDirectDisplayID, UInt32) -> Int32

    private final class API: @unchecked Sendable {
        private let library: UnsafeMutableRawPointer
        let get: Get
        let set: Set?
        let register: Register?
        let unregister: Unregister?

        init?() {
            guard let library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
                                       RTLD_LAZY | RTLD_LOCAL) else { return nil }
            guard let get = dlsym(library, "DisplayServicesGetBrightness") else {
                dlclose(library)
                return nil
            }
            self.library = library
            self.get = unsafeBitCast(get, to: Get.self)
            set = dlsym(library, "DisplayServicesSetBrightness").map { unsafeBitCast($0, to: Set.self) }
            register = dlsym(library, "DisplayServicesRegisterForBrightnessChangeNotifications").map { unsafeBitCast($0, to: Register.self) }
            unregister = dlsym(library, "DisplayServicesUnregisterForBrightnessChangeNotifications").map { unsafeBitCast($0, to: Unregister.self) }
        }

        deinit { dlclose(library) }
    }

    private let api: API
    private var registeredDisplay: CGDirectDisplayID?
    private(set) var display: CGDirectDisplayID?

    // DisplayServices passes an integer observer token through the CF callback.
    private static let changes = Notification.Name("jpy.DisplayBrightnessChanged")

    nonisolated init?() {
        guard let api = API() else { return nil }
        self.api = api
    }

    deinit {
        if let registeredDisplay { _ = api.unregister?(registeredDisplay, registeredDisplay) }
    }

    func updateDisplay() {
        let next = NSScreen.screens.compactMap {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        }.first { CGDisplayIsBuiltin($0) != 0 && CGDisplayIsActive($0) != 0 }

        if next == display { return }
        if let registeredDisplay { _ = api.unregister?(registeredDisplay, registeredDisplay) }
        registeredDisplay = nil
        display = next
        guard let next, let register = api.register, api.unregister != nil else { return }

        let status = register(next, next) { _, observer, _, _, _ in
            guard let observer else { return }
            let display = UInt32(truncatingIfNeeded: UInt(bitPattern: observer))
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: DisplayBrightness.changes, object: display)
            }
        }
        if status == 0 { registeredDisplay = next }
    }

    func observe(change: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: Self.changes, object: nil, queue: .main) { [weak self] event in
            MainActor.assumeIsolated {
                guard let display = self?.display, event.object as? CGDirectDisplayID == display else { return }
                change()
            }
        }
    }

    var level: Double? {
        guard let display, CGDisplayIsAsleep(display) == 0 else { return nil }
        var level: Float = 0
        guard api.get(display, &level) == 0, level.isFinite else { return nil }
        return min(max(Double(level), 0), 1)
    }

    func step(up: Bool, fine: Bool, pointer: CGPoint) -> Double? {
        guard let display, CGDisplayIsActive(display) != 0, CGDisplayBounds(display).contains(pointer),
              let set = api.set, let level else { return nil }
        let target = MediaKey.steppedLevel(level, up: up, fine: fine)
        return set(display, Float(target)) == 0 ? target : nil
    }

    static func isClearStep(from old: Double, to next: Double) -> Bool {
        let step = 1.0 / 16
        let target = (next / step).rounded() * step
        return abs(next - old) >= step * 0.7 && abs(next - target) <= 0.008
    }
}
