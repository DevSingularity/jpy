import AppKit
import ApplicationServices

/// Whether macOS lets jpy act on other apps: move their windows and press keys in them.
/// The answer can change at any time, so ask again instead of keeping it.
struct AppAccess: Sendable {
    /// macOS 27.3 lets people choose the apps. Before that it was all or nothing.
    enum Reach: Sendable { case nothing, chosenApps, everyApp }

    struct Keys: Sendable {
        let app: String
        let everyApp: String

        /// Looked up while running, because SDKs before 27.3 do not have them and Apple asks not to spell out their values.
        static let system: Keys? = {
            func find(_ name: String) -> String? {
                let anywhere = UnsafeMutableRawPointer(bitPattern: -2)
                return dlsym(anywhere, name)?.assumingMemoryBound(to: CFString.self).pointee as String?
            }
            guard let app = find("kAXTrustedCheckOptionTargetBundleIdentifier"), let everyApp = find("kAXTrustedCheckTargetAllApplications") else { return nil }
            return Keys(app: app, everyApp: everyApp)
        }()
    }

    static let system = AppAccess()

    // Replaced in tests.
    var version = ProcessInfo.processInfo.operatingSystemVersion
    var keys = Keys.system
    var isTrusted: @Sendable ([String: any Sendable]) -> Bool = {
        // macOS 26 crashes on options that do not say whether to prompt.
        $0.isEmpty ? AXIsProcessTrusted() : AXIsProcessTrustedWithOptions([prompt: false].merging($0) { $1 } as CFDictionary)
    }
    var focus: @Sendable (pid_t) -> AXError = { AXUIElement.focusError(of: $0) }
    var open: @Sendable (URL) -> Void = { NSWorkspace.shared.open($0) }

    private static let prompt = "AXTrustedCheckOptionPrompt"
    private var choosesApps: Bool { (version.majorVersion, version.minorVersion) >= (27, 3) }

    /// What System Settings calls it.
    var name: String {
        choosesApps ? "System & App Protection Override" : version.majorVersion == 27 ? "Device Control and Data Access" : "Accessibility"
    }

    // The newer names are too long for a tile.
    var offTitle: String { version.majorVersion < 27 ? "\(name) access is off" : "jpy is not allowed yet" }
    var shortName: String { version.majorVersion < 27 ? name : "a permission" }

    /// An older jpy leaves its line behind, switched on, and macOS does not tell which build it belongs to. Two lines in half a tile.
    var howTo: String {
        choosesApps ? "Add jpy with + in the list that opens. Already there? Remove it first."
            : "Turn on jpy in the list that opens. Already on? Remove it there with −, then add it again."
    }

    var settingsPage: URL {
        // The old address only leads to the top of Privacy & Security there.
        let pane = choosesApps ? "com.apple.settings.PrivacySecurity.extension" : "com.apple.preference.security"
        return URL(string: "x-apple.systempreferences:\(pane)?Privacy_Accessibility")!
    }

    var reach: Reach {
        guard isTrusted([:]) else { return .nothing }
        guard choosesApps else { return .everyApp }
        // The plain answer is yes as soon as one app is allowed.
        guard let keys, isTrusted([keys.app: keys.everyApp]) else { return .chosenApps }
        return .everyApp
    }

    /// `app` is a bundle identifier. An app without one is allowed only together with all others.
    func mayAct(on app: String?) -> Bool {
        switch reach {
        case .nothing: false
        case .everyApp: true
        case .chosenApps: if let keys, let app { isTrusted([keys.app: app]) } else { false }
        }
    }

    /// For the moment before acting. `mayAct` is only advice, and an app set to Ask First still refuses
    /// until the person answers the question this brings up. No clear answer counts as a refusal.
    func isAccepted(by pid: pid_t?) async -> Bool {
        switch reach {
        case .nothing: return false
        case .everyApp: return true
        case .chosenApps:
            guard let pid else { return false }
            let answer = await Task.detached { [focus] in focus(pid) }.value
            return [.success, .noValue, .attributeUnsupported].contains(answer)
        }
    }

    /// Whether this answer means that one app stays closed to jpy. Before 27.3 that cannot be, and the app just has no window to offer.
    func isRefusal(_ answer: AXError) -> Bool { answer == .apiDisabled && reach == .chosenApps }

    /// Only from a button. Without an app, for all of them.
    func request(for app: String? = nil) {
        guard choosesApps else { return _ = isTrusted([Self.prompt: true]) }
        if let keys { _ = isTrusted([Self.prompt: true, keys.app: app ?? keys.everyApp]) }
        // The question may not appear there, and jpy is not on the list by itself.
        if app == nil { open(settingsPage) }
    }
}
