import AppKit
import Darwin

/// Where a session runs, found from the process that called the hook.
struct AgentHost: Equatable, Sendable {
    /// The hook's ancestors, nearest first.
    var ancestors: [pid_t] = []
    /// The tool itself. The session is over when it exits.
    var owner: pid_t?
    var iTermSession: String?
    var bundle: String?

    var isKnown: Bool { !ancestors.isEmpty }

    init(ancestors: [pid_t] = [], owner: pid_t? = nil, iTermSession: String? = nil, bundle: String? = nil) {
        self.ancestors = ancestors
        self.owner = owner
        self.iTermSession = iTermSession.flatMap { $0.wholeMatch(of: #/w\d{1,4}t\d{1,4}p\d{1,4}:[0-9A-Fa-f\-]{36}/#) == nil ? nil : $0 }
        self.bundle = bundle.flatMap { $0.wholeMatch(of: #/[A-Za-z0-9.\-]{1,128}/#) == nil ? nil : $0 }
    }

    static func caller(_ pid: pid_t, iTermSession: String?, bundle: String?) -> Self {
        let wrappers: Set<String> = ["sh", "bash", "zsh", "dash", "fish", "perl", "env"]
        var ancestors: [pid_t] = []
        var owner: pid_t?
        var next = parent(of: pid)?.pid
        while let pid = next, pid > 1, ancestors.count < 32, !ancestors.contains(pid) {
            ancestors.append(pid)
            guard let process = parent(of: pid) else { break }
            // Versions such as "perl5.34" run under their own name.
            if owner == nil, !wrappers.contains(process.name), !process.name.hasPrefix("perl") { owner = pid }
            next = process.pid
        }
        return Self(ancestors: ancestors, owner: owner, iTermSession: iTermSession, bundle: bundle)
    }

    /// The name of a process and the pid of its parent.
    private static func parent(of pid: pid_t) -> (pid: pid_t, name: String)? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return (info.kp_eproc.e_ppid, name)
    }

    /// The app whose window holds the session. A multiplexer has no window, so there the first app it was started from counts.
    @MainActor var app: NSRunningApplication? {
        func isWindowed(_ app: NSRunningApplication) -> Bool {
            app.activationPolicy == .regular && app.processIdentifier != getpid()
        }
        for pid in ancestors {
            if let app = NSRunningApplication(processIdentifier: pid), isWindowed(app) { return app }
        }
        return bundle.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first(where: isWindowed) }
    }

    /// iTerm2 documents a link to one session. Other terminals need a permission for that, so they come to the front as they are.
    @MainActor func show() -> Bool {
        guard let app, let location = app.bundleURL else { return false }
        let configuration = NSWorkspace.OpenConfiguration()
        if app.bundleIdentifier == "com.googlecode.iterm2", let iTermSession,
           let link = URL(string: "iterm2:reveal?sessionid=\(iTermSession)") {
            NSWorkspace.shared.open([link], withApplicationAt: location, configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: location, configuration: configuration)
        }
        return true
    }
}
