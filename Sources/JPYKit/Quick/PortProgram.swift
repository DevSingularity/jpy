import AppKit

/// A program of this person that waits for connections.
struct PortProgram: Hashable, Sendable {
    var pid: pid_t
    /// Another program can get the same number later.
    var started: UInt64
    var name: String
    var port: UInt16
    /// Where it was started, which tells one project from another.
    var folder: String?
    /// macOS starts its own again.
    var isPartOfMacOS = false

    /// "port 3000".
    static func port(in text: String) -> UInt16? {
        text.wholeMatch(of: #/port[ :]\s*(\d{1,5})/#.ignoresCase()).flatMap { UInt16($0.1) }.flatMap { $0 > 0 ? $0 : nil }
    }

    /// macOS tells nothing about the programs of other people.
    static func listening(on port: UInt16) -> [PortProgram] {
        SystemSampler.ownProcesses().filter { isListening($0, port) }.compactMap { PortProgram($0, port) }
    }

    private init?(_ pid: pid_t, _ port: UInt16) {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        var letters = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let path = proc_pidpath(pid, &letters, UInt32(letters.count)) > 0 ? String(cString: letters) : ""
        let file = (path as NSString).lastPathComponent
        self.init(pid: pid, started: info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec, name: file.isEmpty ? "Program \(pid)" : UntrustedText.name(file, limit: 40), port: port, folder: Self.folder(pid),
                  isPartOfMacOS: ["/System/Library/CoreServices/", "/System/Library/PrivateFrameworks/", "/usr/libexec/", "/usr/sbin/"].contains { path.hasPrefix($0) })
    }

    init(pid: pid_t, started: UInt64 = 0, name: String, port: UInt16, folder: String? = nil, isPartOfMacOS: Bool = false) {
        (self.pid, self.started, self.name, self.port, self.folder, self.isPartOfMacOS) = (pid, started, name, port, folder, isPartOfMacOS)
    }

    private static func folder(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty || path == "/" ? nil : UntrustedText.name((path as NSString).abbreviatingWithTildeInPath, limit: 80)
    }

    private static func isListening(_ pid: pid_t, _ port: UInt16) -> Bool {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return false }
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 16)
        let read = files.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        return files.prefix(max(0, Int(read)) / MemoryLayout<proc_fdinfo>.stride).contains { file in
            guard file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { return false }
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size, info.psi.soi_kind == Int32(SOCKINFO_TCP) else { return false }
            let tcp = info.psi.soi_proto.pri_tcp
            return tcp.tcpsi_state == Int32(TSI_S_LISTEN) && UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport).byteSwapped == port
        }
    }

    /// True once nothing of it listens there any more.
    func end() async -> Bool {
        // The same number can belong to something else by now.
        guard isStillThere() else { return true }
        // An app with windows may want to ask about something that is not saved.
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular { app.terminate() } else { kill(pid, SIGTERM) }
        for _ in 0..<30 {
            try? await Task.sleep(for: .milliseconds(100))
            if !isStillThere() { return true }
        }
        return false
    }

    private func isStillThere() -> Bool { Self.listening(on: port).contains(self) }
}
