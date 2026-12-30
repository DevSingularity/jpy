import Foundation

/// Settings kept in memory. A suite of its own leaves a file in the Preferences folder, even after everything in it is removed.
final class MemoryDefaults: UserDefaults {
    var stored: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { stored[key] }
    override func data(forKey key: String) -> Data? { stored[key] as? Data }
    override func string(forKey key: String) -> String? { stored[key] as? String }
    override func stringArray(forKey key: String) -> [String]? { stored[key] as? [String] }
    override func bool(forKey key: String) -> Bool { stored[key] as? Bool ?? false }
    override func integer(forKey key: String) -> Int { stored[key] as? Int ?? 0 }
    override func double(forKey key: String) -> Double { stored[key] as? Double ?? 0 }
    override func set(_ value: Any?, forKey key: String) { stored[key] = value }
    override func set(_ value: Bool, forKey key: String) { stored[key] = value }
    override func set(_ value: Int, forKey key: String) { stored[key] = value }
    override func set(_ value: Double, forKey key: String) { stored[key] = value }
    override func removeObject(forKey key: String) { stored[key] = nil }
}
