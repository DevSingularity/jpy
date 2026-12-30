import AppKit

/// Asks once for each version whether jpy should move to Applications.
@MainActor
struct InstallOffer {
    struct Words: Equatable {
        var title: String
        var text: String
        var yes: String?
    }

    static let askedKey = "askedToMove"

    static func isDue(isTemporary: Bool, version: String, asked: String?) -> Bool { isTemporary && asked != version }

    static func words(for plan: AppInstaller.Plan) -> Words {
        let reason = "jpy is open from a disk image or a temporary place, so it cannot stay there."
        return switch plan {
        case .copy:
            Words(title: "Move jpy to Applications?",
                  text: "\(reason) It can copy itself to Applications and reopen. If macOS refuses again, click Open Anyway once more in System Settings, Privacy & Security.",
                  yes: "Move and reopen")
        case .replace(let old):
            Words(title: "Replace jpy \(old) in Applications?",
                  text: "\(reason) It can take the place of the older one, which goes to the Trash. If macOS refuses again, click Open Anyway once more in System Settings, Privacy & Security.",
                  yes: "Replace and reopen")
        case .openInstalled(let version):
            Words(title: "jpy is already in Applications",
                  text: "\(reason) Open the one in Applications instead\(version.map { ", version \($0)" } ?? "")? Nothing is replaced.",
                  yes: "Open that one")
        case .blocked:
            Words(title: "jpy cannot move to Applications",
                  text: "\(reason) Something else there is already called jpy. Rename it, then drag jpy to Applications.")
        }
    }

    /// Returns true when another copy is taking over and this one should not start.
    static func makeIfDue(bundle: URL = Bundle.main.bundleURL, defaults: UserDefaults = .standard) -> Bool {
        let version = AppVersion.current?.description ?? ""
        guard isDue(isTemporary: AppInstaller.isTemporary(bundle), version: version, asked: defaults.string(forKey: askedKey)) else { return false }
        defaults.set(version, forKey: askedKey)
        let installer = AppInstaller(source: bundle), plan = installer.plan
        guard ask(words(for: plan)) else { return false }
        do {
            switch plan {
            case .copy, .replace: try installer.install(plan)
            case .openInstalled, .blocked: break
            }
        } catch {
            tell("jpy could not move", "\(error.localizedDescription) You can drag jpy to Applications yourself.")
            return false
        }
        reopen(installer.target)
        return true
    }

    private static func reopen(_ app: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        // Otherwise macOS only brings this copy forward.
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [SingleInstance.takeoverFlag, String(getpid())]
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in
            Task { @MainActor in
                if error != nil { tell("jpy is in Applications", "macOS did not open it. Open it from there, and click Open Anyway in System Settings, Privacy & Security, if macOS refuses.") }
                NSApp.terminate(nil)
            }
        }
    }

    private static func ask(_ words: Words) -> Bool {
        let alert = NSAlert()
        alert.messageText = words.title
        alert.informativeText = words.text
        if let yes = words.yes { alert.addButton(withTitle: yes) }
        alert.addButton(withTitle: words.yes == nil ? "OK" : "Not now")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn && words.yes != nil
    }

    private static func tell(_ title: String, _ text: String) { _ = ask(Words(title: title, text: text)) }
}
