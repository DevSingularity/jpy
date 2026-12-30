import Darwin
import Foundation

struct AgentPaths: Sendable {
    let codex: URL
    let claude: URL
    let claudeLimits: URL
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
            executableDirectories: path + [
                home.appending(path: ".local/bin"), URL(fileURLWithPath: "/usr/local/bin"), URL(fileURLWithPath: "/opt/homebrew/bin"),
            ]
        )
    }

    subscript(tool: AgentTool) -> URL { tool == .codex ? codex : claude }

    /// Where each tool documents hooks for all projects.
    func hookFile(_ tool: AgentTool) -> URL {
        self[tool].deletingLastPathComponent().appending(path: tool == .codex ? "hooks.json" : "settings.json")
    }
}

struct AgentLogInfo {
    struct Identity: Hashable {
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

struct AgentLogState {
    var offset: UInt64 = 0
    var lastReadSize: UInt64?
    var lastModified: Date?
    var project: String?
    var verb: AgentVerb = .thinking
    var claudeUsage: [ClaudeUsageKey: AgentUsage] = [:]
    var codexUsage: [CodexUsageKey: CodexUsageSample] = [:]
    var codexLimits: (date: Date, limits: AgentLimits)?
    var turn: AgentTurn?
    var thread: String?
    var parent: String?
    private var boundaryHash: Int?
    private var codexTotal: AgentTokens?

    var hasSummary: Bool { !claudeUsage.isEmpty || !codexUsage.isEmpty || codexLimits != nil }

    /// Starts near the end, for a closed notch that has never read this file.
    init(tailOf file: AgentLogInfo, tool: AgentTool, parser: AgentLogParser) throws {
        let handle = try file.open()
        defer { try? handle.close() }
        let length: UInt64 = 256 * 1024
        guard file.size > length else { return }
        // Codex names a session only on the first line.
        if tool == .codex, let head = try handle.read(upToCount: Int(length)), let end = head.firstIndex(of: 0x0A),
           let entry = parser.parse(head[..<end], tool: tool) { absorb(entry) }
        offset = file.size - length
        boundaryHash = try fingerprint(handle)
    }

    init() {}

    mutating func read(_ file: AgentLogInfo, tool: AgentTool, parser: AgentLogParser) throws {
        guard lastReadSize != file.size || lastModified != file.modified else { return }
        let handle = try file.open()
        defer { try? handle.close() }

        let rewritten = lastReadSize.map { file.size <= $0 } ?? false
        if rewritten || (offset > 0 && (try? fingerprint(handle)) != boundaryHash) {
            self = Self()
        }

        try handle.seek(toOffset: offset)
        var cursor = offset
        var unfinished = Data()
        while cursor < file.size, !Task.isCancelled {
            let bytesRead = try autoreleasepool {
                let length = Int(min(file.size - cursor, 256 * 1024))
                guard let chunk = try handle.read(upToCount: length), !chunk.isEmpty else { return 0 }
                var remaining = chunk[...]
                while let newline = remaining.firstIndex(of: 0x0A) {
                    let line = remaining.prefix(upTo: newline)
                    if unfinished.isEmpty {
                        if let entry = parser.parse(line, tool: tool) { absorb(entry) }
                    } else {
                        unfinished.append(line)
                        if let entry = parser.parse(unfinished, tool: tool) { absorb(entry) }
                        unfinished = Data()
                    }
                    offset = cursor + UInt64(newline - chunk.startIndex + 1)
                    remaining = remaining.suffix(from: newline + 1)
                }
                unfinished.append(remaining)
                return chunk.count
            }
            guard bytesRead > 0 else { break }
            cursor += UInt64(bytesRead)
        }

        boundaryHash = try fingerprint(handle)
        if cursor == file.size {
            lastReadSize = file.size
            lastModified = file.modified
        }
    }

    private func fingerprint(_ handle: FileHandle) throws -> Int? {
        guard offset > 0 else { return nil }
        let count = Int(min(offset, 64))
        try handle.seek(toOffset: offset - UInt64(count))
        return try handle.read(upToCount: count)?.hashValue
    }

    private mutating func absorb(_ entry: AgentLogEntry) {
        switch entry {
        case let .claude(usage, key, project, verb, mark, date):
            if let date { absorb(mark, at: date) }
            if let usage, let key { claudeUsage[key] = usage }
            if let project { self.project = project }
            if let verb { self.verb = verb }
        case let .codexUsage(date, total, last, limits):
            if let limits, codexLimits.map({ $0.date <= date }) ?? true {
                codexLimits = (date, limits)
            }
            guard let total else { return }
            let previous = codexTotal
            codexTotal = total
            let sample: CodexUsageSample
            if total == previous {
                sample = CodexUsageSample(tokens: 0, origin: .repeated)
            } else if let increase = previous.flatMap({ total.increase(over: $0) }) ?? last {
                sample = CodexUsageSample(tokens: increase.countedTokens, origin: previous == nil ? .baseline : .measured)
            } else {
                return
            }
            let key = CodexUsageKey(date: date, total: total)
            codexUsage[key] = codexUsage[key].map { .preferred($0, sample) } ?? sample
        case .turn(let mark, let date):
            absorb(mark, at: date)
        case let .thread(id, parent, project):
            // A copied session repeats the first line of the one it came from.
            if thread == nil { (thread, self.parent) = (id, parent) }
            if let project { self.project = project }
        case .project(let project):
            self.project = project
        case .verb(let verb):
            self.verb = verb
        }
    }

    private mutating func absorb(_ mark: AgentTurnMark, at date: Date) {
        if turn == nil { turn = AgentTurn(mark, at: date) } else { turn?.absorb(mark, at: date) }
    }
}
