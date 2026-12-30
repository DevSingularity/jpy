import AppKit

/// Two copies would both watch the clipboard and draw on the notch, so the one that started first stays, unless the other is newer.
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

    /// Opening an app that already runs asks it to show itself. Links go to it instead.
    @MainActor static func handOver(to app: NSRunningApplication, links: [URL]) {
        guard links.isEmpty else {
            LinkRelay.pass(on: links)
            return NSApp.terminate(nil)
        }
        guard let url = app.bundleURL else { return NSApp.terminate(nil) }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }
}

/// Lets a newer jpy take the place of an older one that is still open, instead of handing over to it.
extension SingleInstance {
    private struct Record: Codable { var pid: pid_t; var version: AppVersion }

    /// Another copy, as far as taking its place goes.
    struct Other {
        /// The usual Quit, so it saves first.
        var quit: () -> Void
        var isGone: () -> Bool
    }

    static let recordKey = "openCopy"

    /// Each copy says which version it is, because an app replaced while it is open no longer has its own Info.plist.
    static func remember(pid: pid_t = getpid(), version: AppVersion? = .current, in defaults: UserDefaults = .standard) {
        guard let version else { return }
        defaults.set(try? JSONEncoder().encode(Record(pid: pid, version: version)), forKey: recordKey)
    }

    /// Asks an older copy to quit and waits. One that stays, or did not say its version, is left alone.
    static func replaceOlder(with version: AppVersion?, defaults: UserDefaults = .standard, patience: Int = 200, pause: () -> Void = { usleep(50_000) },
                             find: (pid_t) -> Other? = running) {
        guard let version, let record = defaults.data(forKey: recordKey).flatMap({ try? JSONDecoder().decode(Record.self, from: $0) }),
              record.version < version, let old = find(record.pid) else { return }
        old.quit()
        for _ in 0..<patience where !old.isGone() { pause() }
    }

    /// The number may belong to another app by now.
    private static func running(_ pid: pid_t) -> Other? {
        guard pid != getpid(), let id = Bundle.main.bundleIdentifier, let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier == id else { return nil }
        return Other { app.terminate() } isGone: { kill(pid, 0) != 0 && errno == ESRCH }
    }
}

/// Carries links from a second copy to the first. Any app may send one, the same as any app may open one,
/// so what arrives gets the same strict reading.
@MainActor
final class LinkRelay {
    nonisolated static let name = Notification.Name("dev.devsingularity.jpy.link")
    private let observer: NSObjectProtocol

    init(name: Notification.Name = LinkRelay.name, receive: @escaping @MainActor (URL) -> Void) {
        observer = DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
            let link = (note.object as? String).flatMap(URL.init(string:))
            MainActor.assumeIsolated { if let link { receive(link) } }
        }
    }

    deinit { DistributedNotificationCenter.default().removeObserver(observer) }

    static func pass(on links: [URL], name: Notification.Name = LinkRelay.name) {
        for link in links.compactMap({ ActivityID(link: $0)?.link }) {
            DistributedNotificationCenter.default().postNotificationName(name, object: link.absoluteString, userInfo: nil, deliverImmediately: true)
        }
    }
}
