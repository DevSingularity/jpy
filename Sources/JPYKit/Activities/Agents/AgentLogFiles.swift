import Darwin
import Foundation

struct AgentPaths: Sendable {
    let codex: URL
    let claude: URL
    let claudeLimits: URL
    /// Numbers from earlier readings. nil keeps nothing.
    var tokenStore: URL?
    var executableDirectories: [URL] = []

    static func local(home: URL, environment: [String: String]) -> Self {
        func base(_ key: String, defaultName: String) -> URL {
            guard let path = environment[key], !path.isEmpty else { return home.appending(path: defaultName) }
            return URL(fileURLWithPath: NSString(string: path).expandingTildeInPath, isDirectory: true)
        }

        let path = (environment["PATH"] ?? "").split(separator: ":").map {
            URL(fileURLWithPath: String($0), isDirectory: true)
        }
        return Self(
            codex: base("CODEX_HOME", defaultName: ".codex").appending(path: "sessions"),
            claude: base("CLAUDE_CONFIG_DIR", defaultName: ".claude").appending(path: "projects"),
            claudeLimits: home.appending(path: "Library/Application Support/jpy/claude-limits.json"),
            tokenStore: home.appending(path: "Library/Application Support/jpy/agent-tokens"),
            executableDirectories: path + [
                home.appending(path: ".local/bin"), URL(fileURLWithPath: "/usr/local/bin"), URL(fileURLWithPath: "/opt/homebrew/bin"),
            ]
        )
    }

    static var standard: Self { local(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment) }

    /// Whether Codex or Claude Code ever kept a session here.
    var isUsed: Bool { AgentTool.allCases.contains { FileManager.default.fileExists(atPath: self[$0].path) } }

    subscript(tool: AgentTool) -> URL { tool == .codex ? codex : claude }

    /// Where each tool documents hooks for all projects.
    func hookFile(_ source: AgentSource) -> URL {
        self[source].deletingLastPathComponent().appending(path: source.tool == .codex ? "hooks.json" : "settings.json")
    }

    subscript(source: AgentSource) -> URL {
        source.folder.map { URL(fileURLWithPath: $0, isDirectory: true).appending(path: source.tool.sessionsFolder) } ?? self[source.tool]
    }

    /// The status line of a chosen folder saves its limits there, so accounts do not overwrite each other.
    func claudeLimits(of source: AgentSource, isOnly: Bool) -> URL {
        guard let folder = source.folder else { return claudeLimits }
        let own = URL(fileURLWithPath: folder, isDirectory: true).appending(path: ClaudeLimitSetup.limitsName)
        return isOnly && !FileManager.default.fileExists(atPath: own.path) ? claudeLimits : own
    }
}

struct AgentLogInfo: Sendable {
    struct Identity: Hashable, Sendable {
        let device: dev_t
        let inode: ino_t
    }

    let url: URL
    let identity: Identity
    let modified: Date
    let size: UInt64

    init?(url: URL) {
        var metadata = stat()
        let result = url.withUnsafeFileSystemRepresentation { path in
            path.map { lstat($0, &metadata) } ?? -1
        }
        guard result == 0, metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size >= 0 else { return nil }

        self.url = url
        identity = Identity(device: metadata.st_dev, inode: metadata.st_ino)
        modified = Date(timeIntervalSince1970: Double(metadata.st_mtimespec.tv_sec) + Double(metadata.st_mtimespec.tv_nsec) / 1e9)
        size = UInt64(metadata.st_size)
    }

    func open() throws -> FileHandle {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

        var metadata = stat()
        guard fstat(descriptor, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              identity == Identity(device: metadata.st_dev, inode: metadata.st_ino) else {
            Darwin.close(descriptor)
            throw POSIXError(.EIO)
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
}

struct AgentLogInventory {
    var files: [AgentLogInfo] = []
    var exists = false
    var incomplete = false

    init(root: URL, since: Date) {
        let manager = FileManager.default
        exists = manager.fileExists(atPath: root.path)
        guard exists else { return }
        var incomplete = false
        guard let entries = manager.enumerator(
            at: root, includingPropertiesForKeys: [], options: [.skipsHiddenFiles],
            errorHandler: { _, _ in incomplete = true; return true }
        ) else {
            self.incomplete = true
            return
        }

        for case let url as URL in entries {
            if Task.isCancelled { break }
            guard url.pathExtension == "jsonl", let file = AgentLogInfo(url: url), file.modified >= since else { continue }
            files.append(file)
        }
        self.incomplete = incomplete
    }
}
