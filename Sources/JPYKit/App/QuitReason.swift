import AppKit

/// Why macOS asks jpy to quit.
enum QuitReason {
    /// A logout, a restart or a shutdown.
    static func endsSession(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let reason = event?.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))?.enumCodeValue else { return false }
        return [kAELogOut, kAEReallyLogOut, kAERestart, kAEShowRestartDialog, kAEShutDown, kAEShowShutdownDialog].contains { OSType($0) == reason }
    }

    /// While an app has a question or a sheet open, macOS calls the shutdown off without asking the app. One of jpy's is no reason to keep a Mac on.
    @MainActor static func clearTheWay(for event: NSAppleEventDescriptor?, windows: [NSWindow]) {
        guard endsSession(event) else { return }
        windows.forEach { $0.preventsApplicationTerminationWhenModal = false }
    }
}
