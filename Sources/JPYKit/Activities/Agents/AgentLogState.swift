import Foundation

/// The same number for the same bytes on every start, unlike `Hasher`.
enum StableHash {
    static func of(_ parts: UnsafeRawBufferPointer...) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for part in parts {
            for byte in part { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
            hash = (hash ^ 0x1FF) &* 0x100_0000_01B3
        }
        return hash
    }

    static func of(_ text: String, _ other: String? = nil) -> UInt64 {
        var text = text, other = other
        return text.withUTF8 { first in
            guard other != nil else { return of(UnsafeRawBufferPointer(first)) }
            return other!.withUTF8 { of(UnsafeRawBufferPointer(first), UnsafeRawBufferPointer($0)) }
        }
    }
}

/// What one log says so far, and where reading goes on.
struct AgentLogState: Sendable, Equatable {
    struct Limits: Sendable, Equatable {
        var date: Date
        var limits: AgentLimits
    }

    var offset: UInt64 = 0
    var lastReadSize: UInt64?
    var lastModified: Date?
    var boundary: UInt64?
    var project: String?
    var verb: AgentVerb = .thinking
    var claudeUsage: [ClaudeUsageKey: AgentUsage] = [:]
    var codexUsage: [CodexUsageKey: CodexUsageSample] = [:]
    var codexTotal: AgentTokens?
    var codexLimits: Limits?
    var turn: AgentTurn?
    var thread: UInt64?
    var parent: UInt64?

    var hasSummary: Bool { !claudeUsage.isEmpty || !codexUsage.isEmpty || codexLimits != nil }

    func isCurrent(_ file: AgentLogInfo) -> Bool { lastReadSize == file.size && lastModified == file.modified }

    init() {}

    /// Only the end of a file, for what must be on screen before all of it is read.
    init(tailOf file: AgentLogInfo, tool: AgentTool, lines: AgentLineReader) throws {
        let length: UInt64 = 256 * 1024
        if file.size > length {
            let handle = try file.open()
            defer { try? handle.close() }
            // Codex names a session only on the first line.
            if tool == .codex, let head = try handle.read(upToCount: Int(length)), let end = head.firstIndex(of: 0x0A),
               let entry = lines.parser.parse(head[..<end], tool: tool) { absorb(entry) }
            offset = file.size - length
            boundary = fingerprint(handle)
        }
        try read(file, tool: tool, lines: lines)
    }

    mutating func read(_ file: AgentLogInfo, tool: AgentTool, lines: AgentLineReader) throws {
        guard !isCurrent(file) else { return }
        let handle = try file.open()
        defer { try? handle.close() }

        let isRewritten = lastReadSize.map { file.size <= $0 } ?? false
        if isRewritten || offset > file.size || (offset > 0 && fingerprint(handle) != boundary) { self = Self() }

        var position = offset
        defer { offset = position }
        let isComplete = try lines.read(handle, from: &position, to: file.size) { line in
            if let entry = lines.parser.parse(line, tool: tool) { absorb(entry) }
        }
        offset = position
        boundary = fingerprint(handle)
        if isComplete {
            lastReadSize = file.size
            lastModified = file.modified
        }
    }

    /// The last bytes that were read, to notice a file that was written anew.
    private func fingerprint(_ handle: FileHandle) -> UInt64? {
        guard offset > 0 else { return nil }
        let count = Int(min(offset, 64))
        return withUnsafeTemporaryAllocation(byteCount: count, alignment: 1) { buffer in
            guard pread(handle.fileDescriptor, buffer.baseAddress, count, off_t(offset) - off_t(count)) == count else { return nil }
            return StableHash.of(UnsafeRawBufferPointer(buffer))
        }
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
                codexLimits = Limits(date: date, limits: limits)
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

extension AgentUsage {
    /// Logs must come oldest first.
    static func claude(_ logs: [AgentLogState]) -> [Self] {
        var usage: [ClaudeUsageKey: Self] = [:]
        for log in logs {
            usage.merge(log.claudeUsage) { $0.date > $1.date ? $0 : $1 }
        }
        return Array(usage.values)
    }

    static func codex(_ logs: [AgentLogState]) -> [Self] {
        // Bucket cumulative changes by event day, falling back to last usage at a new or reset baseline. Match replayed rows by original timestamp and total, preferring observations with a known preceding total.
        var unique: [CodexUsageKey: CodexUsageSample] = [:]
        for log in logs {
            unique.merge(log.codexUsage, uniquingKeysWith: CodexUsageSample.preferred)
        }
        return unique.compactMap { $0.value.origin == .repeated ? nil : Self(date: $0.key.date, tokens: $0.value.tokens) }
    }
}
