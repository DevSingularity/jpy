import AppKit
import ObjectiveC.runtime

@MainActor
final class KeyboardLight {
    private typealias Create = @convention(c) (AnyClass, Selector) -> Unmanaged<NSObject>?
    private typealias Probe = @convention(c) (NSObject, Selector, UInt64) -> Bool
    private typealias Read = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Callback = @convention(block) (AnyObject?) -> Void
    private typealias Register = @convention(c) (NSObject, Selector, NSArray, UInt64, Callback) -> Void
    private typealias Unregister = @convention(c) (NSObject, Selector) -> Void

    private static let library = dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness",
                                        RTLD_LAZY | RTLD_LOCAL)

    private let client: NSObject
    private let keyboard: UInt64
    private let readSelector: Selector
    private let read: Read
    private let unregister: Unregister
    private var previous: Double?

    init?(changed: @escaping @MainActor (Double) -> Void) {
        let create = NSSelectorFromString("new")
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        let isBuiltIn = NSSelectorFromString("isKeyboardBuiltIn:")
        let register = NSSelectorFromString("registerNotificationForKeys:keyboardID:block:")
        let unregister = NSSelectorFromString("unregisterKeyboardNotificationBlock")
        guard Self.library != nil, let type = NSClassFromString("KeyboardBrightnessClient"),
              let constructor = class_getClassMethod(type, create),
              let builtIn = class_getInstanceMethod(type, isBuiltIn),
              let start = class_getInstanceMethod(type, register),
              let stop = class_getInstanceMethod(type, unregister),
              class_getInstanceMethod(type, list) != nil,
              let client = unsafeBitCast(method_getImplementation(constructor), to: Create.self)(type, create)?.takeRetainedValue(),
              let keyboards = client.perform(list)?.takeRetainedValue() as? [NSNumber] else { return nil }

        let probe = unsafeBitCast(method_getImplementation(builtIn), to: Probe.self)
        guard let keyboard = keyboards.map(\.uint64Value).first(where: { probe(client, isBuiltIn, $0) }),
              let reader = ["backlightLevelForKeyboard:", "brightnessForKeyboard:"].map(NSSelectorFromString)
                .first(where: { class_getInstanceMethod(type, $0) != nil }),
              let getter = class_getInstanceMethod(type, reader) else { return nil }

        self.client = client
        self.keyboard = keyboard
        readSelector = reader
        read = unsafeBitCast(method_getImplementation(getter), to: Read.self)
        self.unregister = unsafeBitCast(method_getImplementation(stop), to: Unregister.self)
        previous = level

        let monitor = unsafeBitCast(method_getImplementation(start), to: Register.self)
        monitor(client, register, ["KeyboardBacklightBrightness"] as NSArray, keyboard) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, let level = self.level else { return }
                let previous = self.previous
                self.previous = level
                if let previous, abs(level - previous) >= 0.04 { changed(level) }
            }
        }
    }

    deinit { unregister(client, NSSelectorFromString("unregisterKeyboardNotificationBlock")) }

    private var level: Double? {
        let value = Double(read(client, readSelector, keyboard))
        return (0...1).contains(value) ? value : nil
    }
}
