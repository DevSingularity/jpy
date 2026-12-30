import Foundation

/// Keeps what was read for the next start. Numbers only: message and session names are hashed, project names are left out.
enum AgentTokenStore {
    /// By inode alone: the number of a disk can change with a restart.
    typealias Files = [AgentTool: [ino_t: AgentLogState]]

    private struct Problem: Error {}
    /// Raise it when a change in the parser gives other numbers.
    private static let version: UInt64 = 0x6A70_7901
    private static let maximumSize = 64 << 20

    static func load(_ url: URL) -> Files {
        guard let file = AgentLogInfo(url: url), file.size <= maximumSize, let handle = try? file.open() else { return [:] }
        defer { try? handle.close() }
        return (try? handle.readToEnd()).flatMap { try? decode($0) } ?? [:]
    }

    /// Entries from before `oldest` can never be counted again.
    static func save(_ files: Files, since oldest: Date, to url: URL) {
        let data = encode(files, since: oldest)
        guard data.count <= maximumSize else { return }
        let draft = url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent)-\(UUID().uuidString)")
        defer { unlink(draft.path) }
        guard FileManager.default.createFile(atPath: draft.path, contents: data, attributes: [.posixPermissions: 0o600]) else { return }
        rename(draft.path, url.path)
    }

    static func encode(_ files: Files, since oldest: Date) -> Data {
        var words: [UInt64] = [version]
        func add(_ date: Date) { words.append(date.timeIntervalSinceReferenceDate.bitPattern) }
        func add<T>(optional value: T?, _ write: (T) -> Void) {
            words.append(value == nil ? 0 : 1)
            if let value { write(value) }
        }
        func add(_ tokens: AgentTokens) { words += [tokens.input, tokens.cache, tokens.output] }
        func add(_ limit: AgentLimit) { words.append(limit.remaining.bitPattern); add(limit.resetsAt) }

        for (tool, states) in files {
            for (inode, state) in states {
                guard let size = state.lastReadSize, let modified = state.lastModified, modified >= oldest else { continue }
                words += [tool == .codex ? 0 : 1, inode, state.offset, size]
                add(modified)
                add(optional: state.boundary) { words.append($0) }
                add(optional: state.thread) { words.append($0) }
                add(optional: state.parent) { words.append($0) }
                add(optional: state.turn) { turn in
                    add(turn.start)
                    add(optional: turn.end, add)
                    words += [turn.hasAnswer ? 1 : 0, turn.isStartKnown ? 1 : 0]
                }
                add(optional: state.codexLimits) { reading in
                    add(reading.date)
                    add(optional: reading.limits.fiveHour, add)
                    add(optional: reading.limits.weekly, add)
                }
                add(optional: state.codexTotal, add)
                let claude = state.claudeUsage.filter { $0.value.date >= oldest }
                words.append(UInt64(claude.count))
                for (key, usage) in claude { words.append(key.hash); add(usage.date); words.append(usage.tokens) }
                let codex = state.codexUsage.filter { $0.key.date >= oldest }
                words.append(UInt64(codex.count))
                for (key, sample) in codex { add(key.date); add(key.total); words += [sample.tokens, UInt64(sample.origin.rawValue)] }
            }
        }
        words.append(words.withUnsafeBytes { StableHash.of($0) })
        return words.withUnsafeBytes { Data($0) }
    }

    static func decode(_ data: Data) throws -> Files {
        guard data.count % 8 == 0, data.count >= 16 else { throw Problem() }
        var words = [UInt64](repeating: 0, count: data.count / 8)
        _ = words.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        let sum = words.removeLast()
        guard words.withUnsafeBytes({ StableHash.of($0) }) == sum, words[0] == version else { throw Problem() }
        var position = 1
        func next() throws -> UInt64 {
            guard position < words.count else { throw Problem() }
            defer { position += 1 }
            return words[position]
        }
        func number() throws -> Double {
            let value = Double(bitPattern: try next())
            // Seconds of any real date, both ways.
            guard abs(value) < 253_402_300_800 else { throw Problem() }
            return value
        }
        func date() throws -> Date { Date(timeIntervalSinceReferenceDate: try number()) }
        func optional<T>(_ read: () throws -> T) throws -> T? { try next() == 0 ? nil : try read() }
        func tokens() throws -> AgentTokens { AgentTokens(input: try next(), cache: try next(), output: try next()) }
        func limit() throws -> AgentLimit { AgentLimit(remaining: try number(), resetsAt: try date()) }

        var files: Files = [:]
        while position < words.count {
            let tool: AgentTool = try next() == 0 ? .codex : .claude
            let inode = try next()
            var state = AgentLogState()
            state.offset = try next()
            state.lastReadSize = try next()
            state.lastModified = try date()
            state.boundary = try optional(next)
            state.thread = try optional(next)
            state.parent = try optional(next)
            state.turn = try optional {
                AgentTurn(start: try date(), end: try optional(date), hasAnswer: try next() == 1, isStartKnown: try next() == 1)
            }
            state.codexLimits = try optional {
                AgentLogState.Limits(date: try date(), limits: AgentLimits(fiveHour: try optional(limit), weekly: try optional(limit)))
            }
            state.codexTotal = try optional(tokens)
            for _ in 0..<(try next()) {
                let key = ClaudeUsageKey(hash: try next())
                state.claudeUsage[key] = AgentUsage(date: try date(), tokens: try next())
            }
            for _ in 0..<(try next()) {
                let key = CodexUsageKey(date: try date(), total: try tokens())
                let count = try next()
                guard let origin = CodexUsageSample.Origin(rawValue: Int(truncatingIfNeeded: try next())) else { throw Problem() }
                state.codexUsage[key] = CodexUsageSample(tokens: count, origin: origin)
            }
            files[tool, default: [:]][inode] = state
        }
        return files
    }
}
