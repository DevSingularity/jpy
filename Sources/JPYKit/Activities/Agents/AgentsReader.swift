import Foundation

actor AgentsReader {
    private let paths: AgentPaths
    private let parser = AgentLogParser()
    private struct LimitTail {
        let size: UInt64
        let modified: Date
        let reading: (date: Date, limits: AgentLimits)?
    }

    private var limitTails: [AgentLogInfo.Identity: LimitTail] = [:]
    private var cache: [AgentTool: [AgentLogInfo.Identity: AgentLogState]] = [:]

    init(paths: AgentPaths) {
        self.paths = paths
    }

    func compactData(now: Date, tools: [AgentTool], includesLimits: Bool) -> AgentCompactData {
        var data = AgentCompactData()
        for tool in tools where !Task.isCancelled {
            let since = now.addingTimeInterval(tool == .codex && includesLimits ? -AgentLimitWindow.fiveHour.duration : -45)
            let inventory = AgentLogInventory(root: paths[tool], since: since)
            data.writes[tool] = inventory.files.lazy.map(\.modified).max()
            if includesLimits {
                switch tool {
                case .codex: data.limits[tool] = compactCodexLimits(in: inventory.files) ?? AgentLimits()
                case .claude: data.limits[tool] = (try? readClaudeLimits()) ?? AgentLimits()
                }
            }
        }
        return data
    }

    private func compactCodexLimits(in files: [AgentLogInfo]) -> AgentLimits? {
        // A closed notch can start cold, but it should never stream a session to recover a reading.
        let recent = files.sorted { $0.modified > $1.modified }.prefix(4)
        var tails: [AgentLogInfo.Identity: LimitTail] = [:]
        for file in recent where !Task.isCancelled {
            if let tail = limitTails[file.identity], tail.size == file.size, tail.modified == file.modified {
                tails[file.identity] = tail
            } else {
                do {
                    let reading = try readLimitTail(file)
                    tails[file.identity] = LimitTail(size: file.size, modified: file.modified, reading: reading)
                } catch {
                    continue
                }
            }
        }
        limitTails = tails
        let visible = cache[.codex]?.values.compactMap(\.codexLimits).max { $0.date < $1.date }
        let tail = tails.values.compactMap(\.reading).max { $0.date < $1.date }
        if let visible, tail.map({ $0.date < visible.date }) ?? true { return visible.limits }
        return tail?.limits
    }

    private func readLimitTail(_ file: AgentLogInfo) throws -> (date: Date, limits: AgentLimits)? {
        try autoreleasepool {
            let handle = try file.open()
            defer { try? handle.close() }
            let count = min(file.size, 128 * 1024)
            try handle.seek(toOffset: file.size - count)
            guard let data = try handle.read(upToCount: Int(count)) else { return nil }
            let lines = data.split(separator: 0x0A, omittingEmptySubsequences: false)
            let complete = lines.dropLast().dropFirst(file.size > count ? 1 : 0)
            for line in complete.reversed() {
                if let reading = parser.codexLimits(line) { return reading }
            }
            return nil
        }
    }

    func refresh(now: Date, calendar: Calendar, tools: [AgentTool] = AgentTool.allCases) -> [AgentTool: AgentSnapshot] {
        let oldest = now.addingTimeInterval(-15 * 86_400)
        var results: [AgentTool: AgentSnapshot] = [:]

        for tool in tools where !Task.isCancelled {
            let inventory = AgentLogInventory(root: paths[tool], since: oldest)
            guard !Task.isCancelled else { break }
            let activeFiles = Set(inventory.files.map(\.identity))
            var states = (cache.removeValue(forKey: tool) ?? [:]).filter { key, _ in
                inventory.incomplete || activeFiles.contains(key)
            }
            let files = inventory.files.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
            let installed = inventory.exists || paths.executableDirectories.contains {
                FileManager.default.isExecutableFile(atPath: $0.appending(path: tool.executable).path)
            }
            var snapshot = AgentSnapshot(availability: installed ? .ready : .missing, now: now)
            snapshot.incomplete = inventory.incomplete

            for file in files where !Task.isCancelled {
                do {
                    try states[file.identity, default: AgentLogState()].read(file, tool: tool, parser: parser)
                } catch {
                    snapshot.incomplete = true
                }
            }
            cache[tool] = states
            guard !Task.isCancelled else { break }

            if let latest = files.last {
                let state = states[latest.identity]
                snapshot.session = AgentSession(modified: latest.modified, project: state?.project, verb: state?.verb ?? .thinking)
            }
            let summaries = files.compactMap { states[$0.identity] }
            if snapshot.incomplete, !summaries.contains(where: \.hasSummary) { snapshot.availability = .unreadable }

            switch tool {
            case .codex:
                snapshot.days = AgentDay.history(codexUsage(summaries), now: now, calendar: calendar)
                snapshot.limits = summaries.compactMap(\.codexLimits).max { $0.date < $1.date }?.limits ?? AgentLimits()
            case .claude:
                snapshot.days = AgentDay.history(claudeUsage(summaries), now: now, calendar: calendar)
                do {
                    if let limits = try readClaudeLimits() {
                        snapshot.limits = limits
                        if limits.fiveHour != nil || limits.weekly != nil, snapshot.availability == .missing {
                            snapshot.availability = .ready
                        }
                    }
                } catch {
                    snapshot.limitsUnreadable = true
                }
            }
            results[tool] = snapshot
        }
        return results
    }

    private func claudeUsage(_ summaries: [AgentLogState]) -> Dictionary<ClaudeUsageKey, AgentUsage>.Values {
        var usage: [ClaudeUsageKey: AgentUsage] = [:]
        for summary in summaries {
            usage.merge(summary.claudeUsage) { $0.date > $1.date ? $0 : $1 }
        }
        return usage.values
    }

    private func codexUsage(_ summaries: [AgentLogState]) -> [AgentUsage] {
        // Bucket cumulative changes by event day, falling back to last usage at a new or reset baseline. Match replayed rows by original timestamp and total, preferring observations with a known preceding total.
        var unique: [CodexUsageKey: CodexUsageSample] = [:]
        for summary in summaries {
            unique.merge(summary.codexUsage, uniquingKeysWith: CodexUsageSample.preferred)
        }
        return unique.compactMap {
            guard $0.value.origin != .repeated else { return nil }
            return AgentUsage(date: $0.key.date, tokens: $0.value.tokens)
        }
    }

    private func readClaudeLimits() throws -> AgentLimits? {
        guard let file = AgentLogInfo(url: paths.claudeLimits) else { return nil }
        guard file.size <= 16_384 else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try file.open()
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 16_385), data.count <= 16_384 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try parser.claudeLimits(data)
    }
}
