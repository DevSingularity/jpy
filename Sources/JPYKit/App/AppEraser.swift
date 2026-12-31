import AppKit
import ServiceManagement

/// Removes everything jpy stored on this Mac. Each part is passed in, so a test never reaches the real one.
struct AppEraser {
    /// Takes jpy's lines out of the tools' settings and returns the files that still have some.
    var removeHooks: () -> [URL] = { [] }
    var folders: [URL]
    var secrets: any SecretStore
    var removeLoginItem: () throws -> Void
    var clearDefaults: () -> Void

    /// What is still there, in words that say where to find it.
    func erase() -> [String] {
        // First, while the script the lines call is still there.
        var left = removeHooks().map { "jpy’s lines in \($0.path)" }
        left += removeFolders().map { "the folder \($0.path)" }
        let tokens = ConnectorID.allCases.filter { (try? secrets.setSecret(nil, for: $0)) == nil }
        if !tokens.isEmpty { left.append("the token for \(tokens.map(\.title).formatted(.list(type: .and))), in Keychain Access under dev.devsingularity.jpy") }
        do { try removeLoginItem() } catch { left.append("the login item, in System Settings under General") }
        clearDefaults()
        return left
    }

    /// jpy still runs while the message is open, and whatever was under way can end and save just then.
    func erase(telling tell: ([String]) -> Void) {
        let left = erase()
        guard !left.isEmpty else { return }
        tell(left)
        _ = removeFolders()
        clearDefaults()
    }

    private func removeFolders() -> [URL] {
        folders.filter { folder in
            do { try FileManager.default.removeItem(at: folder) } catch CocoaError.fileNoSuchFile { return false } catch { return true }
            return false
        }
    }

    @MainActor static func live(accounts: [AgentAccount]) -> AppEraser {
        let id = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        let library = URL.libraryDirectory
        let helper = AgentHelper.standard
        return AppEraser(
            removeHooks: { helper.removeLines(from: helper.files(with: accounts)) },
            folders: [NoteStore.defaultDirectory, library.appending(path: "Caches/\(id)"), library.appending(path: "HTTPStorages/\(id)"),
                      library.appending(path: "Saved Application State/\(id).savedState")],
            secrets: KeychainStore(),
            removeLoginItem: { if [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) { try SMAppService.mainApp.unregister() } },
            clearDefaults: {
                UserDefaults.standard.removePersistentDomain(forName: id)
                UserDefaults.standard.synchronize()
            })
    }

    /// Leaves without the usual goodbye, because that is when models save what they still hold.
    @MainActor static func eraseAndQuit(_ services: Services) -> Never {
        services.preferences.flush()
        let accounts = services.preferences.values.agentsOptions.accounts
        ActivityID.allCases.forEach { services.model(for: $0).stop() }
        // Copies are written beside everything else.
        services.clipboard.finish()
        live(accounts: accounts).erase { left in
            let alert = NSAlert()
            alert.messageText = "Some things are still there"
            alert.informativeText = "jpy could not remove \(left.formatted(.list(type: .and))). Remove it by hand."
            alert.addButton(withTitle: "Quit")
            alert.runModal()
        }
        exit(0)
    }
}
