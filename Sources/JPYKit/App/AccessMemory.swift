import Foundation
import Observation
import Security

/// Without a certificate, macOS ties this permission to one exact build. After an update the list
/// still shows jpy as allowed, but it is not. Remembering which jpy was allowed tells that apart from a plain no.
@MainActor @Observable
final class AccessMemory {
    static let shared = AccessMemory()
    static let explanation = "macOS forgot jpy after the update. Remove it from the list that opens, then add it again."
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

    /// What macOS remembers too: this very build, or every jpy signed with the same certificate. nil when jpy was not packaged as an app.
    nonisolated private static let build = Bundle.main.bundleIdentifier == nil ? nil : requirement(of: Bundle.main.bundleURL)

    nonisolated static func requirement(of app: URL) -> String? {
        var code: SecStaticCode?, requirement: SecRequirement?, text: CFString?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement,
              SecRequirementCopyString(requirement, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }
}
