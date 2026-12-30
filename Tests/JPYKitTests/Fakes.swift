import Foundation

/// Never touches disk.
final class MemoryDefaults: UserDefaults {
    var stored: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { stored[key] }
    override func data(forKey key: String) -> Data? { stored[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { stored[key] = value }
    override func set(_ value: Bool, forKey key: String) { stored[key] = value }
}

/// The same numbers on every run.
struct Seeded: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
