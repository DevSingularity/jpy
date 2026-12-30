import Foundation
import Observation
import Security

/// Without a paid signature, macOS ties this permission to one exact build. After an update the list
/// still shows jpy as allowed, but it is not. Remembering which build was allowed tells that apart from a plain no.
@MainActor @Observable
final class AccessMemory {
    static let shared = AccessMemory()
    static let explanation = "macOS forgot jpy after the update: remove jpy from the \(AppAccess.system.name) list, then add it again."
    static let settingsPage = AppAccess.system.settingsPage

    private(set) var isForgotten = false
    private static let key = "accessibilityBuild"

    func refresh(defaults: UserDefaults = .standard, build: String? = AccessMemory.build, isTrusted: Bool = AppAccess.system.reach != .nothing) {
        guard let build else { return }
        let old = defaults.string(forKey: Self.key)
        let new = Self.remembered(old, build: build, isTrusted: isTrusted)
        if new != old { defaults.set(new, forKey: Self.key) }
        isForgotten = !isTrusted && new != nil
    }

    /// Both answers are kept or quick once asked.
    nonisolated static func wake() { _ = (AppAccess.system.reach, build) }

    /// The last build that was allowed. nil once this same build was refused, because then the person chose that.
    nonisolated static func remembered(_ old: String?, build: String, isTrusted: Bool) -> String? {
        isTrusted ? build : old == build ? nil : old
    }

    /// The code hash, which is also what macOS remembers. nil when jpy was not packaged as an app.
    nonisolated private static let build: String? = {
        var code: SecCode?, file: SecStaticCode?, info: CFDictionary?
        guard Bundle.main.bundleIdentifier != nil,
              SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &file) == errSecSuccess, let file,
              SecCodeCopySigningInformation(file, [], &info) == errSecSuccess,
              let hash = (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data else { return nil }
        return hash.map { String(format: "%02x", $0) }.joined()
    }()
}
