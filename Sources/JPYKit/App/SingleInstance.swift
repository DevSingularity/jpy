import AppKit

/// Two copies would both watch the clipboard and draw on the notch, so the one that started first stays.
enum SingleInstance {
    struct Copy: Equatable {
        var pid: pid_t
        var started: Date?
    }

    /// Given to a copy that was opened to take over from this process.
    static let takeoverFlag = "--takes-over"

    static func first(_ me: Copy, among others: [Copy], takingOverFrom old: pid_t? = nil) -> Copy? {
        others.filter { $0.pid != me.pid && $0.pid != old && isEarlier($0, than: me) }.min { isEarlier($0, than: $1) }
    }

    /// The same answer in both copies, so two that start together never both quit.
    private static func isEarlier(_ a: Copy, than b: Copy) -> Bool {
        (a.started ?? .distantPast, a.pid) < (b.started ?? .distantPast, b.pid)
    }

    static func replacedPid(_ arguments: [String]) -> pid_t? {
        arguments.firstIndex(of: takeoverFlag).flatMap { arguments.indices.contains($0 + 1) ? pid_t(arguments[$0 + 1]) : nil }
    }

    /// The copy that was already running, if this one should give way.
    @MainActor static func alreadyRunning(arguments: [String] = CommandLine.arguments) -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { !$0.isTerminated }
        let me = NSRunningApplication.current
        let first = first(Copy(pid: me.processIdentifier, started: me.launchDate),
                          among: apps.map { Copy(pid: $0.processIdentifier, started: $0.launchDate) },
                          takingOverFrom: replacedPid(arguments))
        return apps.first { $0.processIdentifier == first?.pid }
    }

    /// Opening an app that already runs asks it to show itself.
    @MainActor static func handOver(to app: NSRunningApplication) {
        guard let url = app.bundleURL else { return NSApp.terminate(nil) }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}
