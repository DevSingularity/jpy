import Foundation

/// macOS has no public call for this. The lock menu item uses the same function.
enum ScreenLock {
    static func lock() -> Bool {
        guard let lock = function else { return false }
        _ = lock()
        return true
    }

    static var isAvailable: Bool { function != nil }

    private static let function: (@convention(c) () -> Int32)? = {
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
              let symbol = dlsym(library, "SACLockScreenImmediate") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)
    }()
}
