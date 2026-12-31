import Darwin
import Foundation

struct ScriptRunner: Sendable {
    var timeout: Duration = .seconds(10)
    var byteLimit = 16_384
    var environment: [String: String]?

    /// Without a shell profile nothing else adds Homebrew, and an app opened from Finder does not have it either.
    private static let homebrew = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin"

    /// One after another.
    private static let queue = DispatchQueue(label: "dev.devsingularity.jpy.script", qos: .utility)
    var queue = Self.queue

    var life = LifeLine.ofApp

    private let active = ActiveRuns()

    /// For when jpy quits. On its own a script would fail at the next line it prints, wherever that is.
    func endAll() { active.each(Self.endProcessTree) }

    func run(_ command: String) async -> ScriptOutput? {
        let cancellation = RunCancellation()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: execute(command, cancellation: cancellation))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private func execute(_ command: String, cancellation: RunCancellation) -> ScriptOutput? {
        let failed = ScriptOutput(text: "", status: .failedToStart)
        guard !cancellation.isCancelled else { return nil }
        guard !command.utf8.contains(0), !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return failed }
        var descriptors: [Int32] = [-1, -1]
        guard pipe(&descriptors) == 0 else { return failed }
        let input = descriptors[0]
        let output = descriptors[1]
        defer { close(input) }
        guard fcntl(input, F_SETFL, O_NONBLOCK) != -1, let pid = active.start({ spawn(command, output: output) }) else {
            close(output)
            return failed
        }
        close(output)

        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        var bytes = Data()
        var truncated = false
        var status = ScriptOutput.Status.timedOut
        var completed = false
        var readHandle = pollfd(fd: input, events: Int16(POLLIN), revents: 0)
        var buffer = [UInt8](repeating: 0, count: 8192)

        @discardableResult
        func drain() -> Int {
            let count = buffer.withUnsafeMutableBytes { read(input, $0.baseAddress, $0.count) }
            if count > 0 {
                let retained = min(count, max(0, byteLimit - bytes.count))
                bytes.append(contentsOf: buffer.prefix(retained))
                truncated = truncated || retained < count
            }
            return count
        }

        while !cancellation.isCancelled, clock.now < deadline {
            var info = siginfo_t()
            // Keep the PID reserved until after its process group has been terminated.
            let result = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT)
            if result == 0, info.si_pid == pid {
                let code = info.si_code == CLD_EXITED ? info.si_status : 128 + info.si_status
                status = .exited(code)
                completed = true
                break
            }
            if result == -1, errno != EINTR {
                active.remove(pid)
                return cancellation.isCancelled ? nil : failed
            }
            if poll(&readHandle, 1, 50) > 0 {
                if readHandle.revents & Int16(POLLIN) != 0 { drain() }
                if readHandle.revents & Int16(POLLHUP) != 0 { readHandle.fd = -1 }
            }
        }

        Self.endProcessTree(pid)
        // Before macOS can give the number to somebody else.
        active.remove(pid)
        var ignored: Int32 = 0
        while waitpid(pid, &ignored, 0) < 0, errno == EINTR {}
        if completed {
            for _ in 0..<32 {
                guard drain() > 0 else { break }
            }
        }
        guard !cancellation.isCancelled else { return nil }
        return ScriptOutput(text: String(decoding: bytes, as: UTF8.self), status: status, truncated: truncated)
    }

    private static func endProcessTree(_ pid: pid_t) {
        // Freeze the group before walking it so a child cannot fork between the walk and the kill.
        kill(-pid, SIGSTOP)
        var pending = [pid]
        var separate = [pid_t]()
        while let parent = pending.popLast() {
            for child in children(of: parent) where parentPID(of: child) == parent {
                if getpgid(child) != pid {
                    guard kill(child, SIGSTOP) == 0 else { continue }
                    separate.append(child)
                }
                pending.append(child)
            }
        }
        kill(-pid, SIGKILL)
        for child in separate.reversed() { kill(child, SIGKILL) }
    }

    private static func children(of parent: pid_t) -> [pid_t] {
        var children = [pid_t](repeating: 0, count: 16)
        while true {
            let count = children.withUnsafeMutableBytes {
                proc_listchildpids(parent, $0.baseAddress, Int32($0.count))
            }
            if count < children.count { return Array(children.prefix(max(0, Int(count)))) }
            children += [pid_t](repeating: 0, count: children.count)
        }
    }

    private static func parentPID(of child: pid_t) -> pid_t? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(child, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        return pid_t(info.pbi_ppid)
    }

    private func spawn(_ command: String, output: Int32) -> pid_t? {
        var attributes: posix_spawnattr_t?
        var actions: posix_spawn_file_actions_t?
        guard posix_spawnattr_init(&attributes) == 0 else { return nil }
        defer { posix_spawnattr_destroy(&attributes) }
        guard posix_spawn_file_actions_init(&actions) == 0 else { return nil }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT)) == 0,
              posix_spawnattr_setpgroup(&attributes, 0) == 0,
              posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) == 0,
              posix_spawn_file_actions_adddup2(&actions, output, STDOUT_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, output, STDERR_FILENO) == 0,
              posix_spawn_file_actions_adddup2(&actions, life.listener, 3) == 0 else { return nil }

        // A login shell can load more commands from dotfiles. Run only the saved source.
        // On the same line, so an error still names the right one.
        var arguments = [strdup("/bin/zsh"), strdup("-f"), strdup("-lc"), strdup(LifeLine.watch + command), nil]
        defer { arguments.forEach { free($0) } }
        guard arguments.dropLast().allSatisfy({ $0 != nil }) else { return nil }
        var environment = environment ?? ProcessInfo.processInfo.environment
        environment["PATH"] = "\(Self.homebrew):\(environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin")"
        var entries = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { entries.forEach { free($0) } }
        guard entries.dropLast().allSatisfy({ $0 != nil }) else { return nil }

        var pid: pid_t = 0
        let result = arguments.withUnsafeMutableBufferPointer { argv in
            entries.withUnsafeMutableBufferPointer { envp in
                posix_spawn(&pid, "/bin/zsh", &actions, &attributes, argv.baseAddress!, envp.baseAddress!)
            }
        }
        return result == 0 ? pid : nil
    }
}

/// A pipe nobody writes to. macOS closes it when jpy ends, also after a crash or a force quit, and then every command ends itself.
final class LifeLine: Sendable {
    static let ofApp = LifeLine()
    /// Waits beside the command, in its group but not in its list of jobs, so `wait` does not wait for it.
    fileprivate static let watch = "{ read -ru 3; kill -KILL 0 } &! exec 3<&-; "

    fileprivate let listener: Int32
    private let holder: Int32

    init() {
        var ends: [Int32] = [-1, -1]
        _ = pipe(&ends)
        // Another program jpy starts must not hold it open. Out of the way of 3 as well, because 3 copied to 3 would be closed.
        let kept = ends.map { fcntl($0, F_DUPFD_CLOEXEC, 10) }
        ends.forEach { close($0) }
        (listener, holder) = (kept[0], kept[1])
    }

    /// What macOS does when jpy is gone.
    func cut() { close(holder) }
}

private final class ActiveRuns: @unchecked Sendable {
    private let lock = NSLock()
    private var running: Set<pid_t> = []
    /// In one step, so ending all never misses one that has just begun.
    func start(_ spawn: () -> pid_t?) -> pid_t? {
        lock.withLock {
            let pid = spawn()
            pid.map { _ = running.insert($0) }
            return pid
        }
    }
    func remove(_ pid: pid_t) { lock.withLock { _ = running.remove(pid) } }
    func each(_ work: (pid_t) -> Void) { lock.withLock { running.forEach(work) } }
}

private final class RunCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool { lock.withLock { cancelled } }
    func cancel() { lock.withLock { cancelled = true } }
}
