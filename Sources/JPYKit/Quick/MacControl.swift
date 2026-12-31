import AppKit
import IOKit.pwr_mgt

/// What Search does to other apps and to the Mac itself. Needs no permission.
@MainActor
enum MacControl {
    /// The ones in the Dock, without jpy and without Finder, which macOS keeps running.
    static func runningApps() -> [AppEntry] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard app.activationPolicy == .regular, app != .current, app.bundleIdentifier != "com.apple.finder",
                  let name = app.localizedName, let path = app.bundleURL?.path else { return nil }
            return AppEntry(name: name, path: path, version: nil)
        }
    }

    /// Asks the app to quit, as its own Quit does, so it can still ask about unsaved work.
    static func quit(_ entry: AppEntry, reopens: Bool) {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL?.path == entry.path }
        if reopens, let app = apps.first { reopen(entry, after: app) }
        apps.forEach { $0.terminate() }
    }

    private static func reopen(_ entry: AppEntry, after app: NSRunningApplication) {
        let center = NSWorkspace.shared.notificationCenter, pid = app.processIdentifier
        let wait = Task {
            for await note in center.notifications(named: NSWorkspace.didTerminateApplicationNotification) {
                guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier == pid else { continue }
                _ = try? await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.path), configuration: .init())
                return
            }
        }
        // By then somebody answered Cancel, and quitting it later should not bring it back.
        Task {
            try? await Task.sleep(for: .seconds(60))
            wait.cancel()
        }
    }

    /// What happened, and whether it worked. A disk in use stays.
    static func ejectDisks(with access: any DiskAccess = SystemDisks()) async -> (text: String, isDone: Bool) {
        let disks = await DiskEjector.list(access)
        guard !disks.isEmpty else { return ("No disk to eject.", false) }
        let busy = await DiskEjector.eject(disks, with: access).busy
        guard busy.isEmpty else { return ("\(DiskEjector.names(busy)) in use. Close what uses it, then try again.", false) }
        return ("Ejected \(DiskEjector.names(disks)). You can unplug now.", true)
    }

    /// False when macOS does not offer it.
    static func sleep() -> Bool {
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        guard port != 0 else { return false }
        Task {
            // Letting go of Return would wake the Mac again.
            try? await Task.sleep(for: .seconds(1))
            IOPMSleepSystem(port)
            IOServiceClose(port)
        }
        return true
    }
}
