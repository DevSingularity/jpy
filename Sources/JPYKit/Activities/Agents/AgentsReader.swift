import Foundation

actor AgentsReader {
    private let paths: AgentPaths
    private let lines = AgentLineReader()
    private struct LimitTail {
        let size: UInt64
        let modified: Date
        let reading: (date: Date, limits: AgentLimits)?
    }

    private var limitTails: [AgentSource: [AgentLogInfo.Identity: LimitTail]] = [:]
    private var tails: [AgentSource: [AgentLogInfo.Identity: AgentLogState]] = [:]
    private var cache: [AgentSource: [AgentLogInfo.Identity: AgentLogState]] = [:]

    private var stored: AgentTokenStore.Files?
    private var completed: Set<AgentSource> = []
    private var hasNews = false
    private var lastSave: ContinuousClock.Instant?

    /// A laptop should stay cool, so more threads are not worth it.
    private static let workers = 2
    /// 14 days in any time zone.
    private static let reach: TimeInterval = 15 * 86_400

    init(paths: AgentPaths) {
        self.paths = paths
    }

    func compactData(now: Date, sources: [AgentSource], includesLimits: Bool, includesRuns: Bool = false) -> AgentCompactData {
        var data = AgentCompactData()
        for source in sources where !Task.isCancelled {
            let reach = max(source.tool == .codex && includesLimits ? AgentLimitWindow.fiveHour.duration : 45, includesRuns ? AgentRun.news : 0)
            let inventory = AgentLogInventory(root: paths[source], since: now.addingTimeInterval(-reach))
            data.writes[source] = inventory.files.lazy.map(\.modified).max()
            if includesRuns { data.runs += recentRuns(recent(inventory.files, now: now, within: AgentRun.news), of: source) }
            if includesLimits {
                switch source.tool {
                case .codex: data.limits[source] = compactCodexLimits(in: inventory.files, of: source) ?? AgentLimits()
                case .claude: data.limits[source] = (try? readClaudeLimits(of: source, among: sources)) ?? AgentLimits()
                }
            }
        }
        return data
    }

    /// Continues where the open tile stopped reading, or starts near the end of a file.
    private func recentRuns(_ files: [AgentLogInfo], of source: AgentSource) -> [AgentRun] {
        var states: [AgentLogInfo.Identity: AgentLogState] = [:]
        for file in files where !Task.isCancelled {
            if var state = cache[source]?[file.identity] {
                guard (try? state.read(file, tool: source.tool, lines: lines)) != nil, !Task.isCancelled else { continue }
                cache[source]?[file.identity] = state
                if state.folder == nil { states[file.identity] = tail(of: file, in: source) }
            } else {
                states[file.identity] = tail(of: file, in: source)
            }
        }
        tails[source] = states
        return Self.runs(files, of: source) { state(of: $0, in: source) }
    }

    private static func threadID(_ hash: UInt64) -> String { String(hash, radix: 16) }

    /// Helpers have logs of their own. They count for the session that started them.
    private static func runs(_ files: [AgentLogInfo], of source: AgentSource, state: (AgentLogInfo.Identity) -> AgentLogState?) -> [AgentRun] {
        let tool = source.tool
        var runs: [String: AgentRun] = [:]
        var helpers: [String: Date] = [:]
        for file in files {
            let state = state(file.identity)
            let path = file.url.path
            if let parent = tool == .codex ? state?.parent.map(threadID) : path.range(of: "/subagents/").map({ String(path[..<$0.lowerBound]) }) {
                helpers[parent] = max(helpers[parent] ?? .distantPast, file.modified)
            } else if let state, let turn = state.turn {
                let id = tool == .codex ? state.thread.map(threadID) ?? path : file.url.deletingPathExtension().path
                let folder = AgentFolder.start(of: state.folder, log: file.url, tool: tool)
                let run = AgentRun(id: id, source: source, project: folder.map(AgentFolder.name), turn: turn, lastWrite: file.modified, folder: folder,
                                   session: tool == .codex ? state.session : file.url.deletingPathExtension().lastPathComponent)
                if runs[id].map({ $0.lastWrite < run.lastWrite }) ?? true { runs[id] = run }
            }
        }
        for (parent, date) in helpers { runs[parent]?.helperWrite = date }
        return Array(runs.values)
    }

    private func compactCodexLimits(in files: [AgentLogInfo], of source: AgentSource) -> AgentLimits? {
        // A closed notch can start cold, but it should never stream a session to recover a reading.
        let recent = files.sorted { $0.modified > $1.modified }.prefix(4)
        var tails: [AgentLogInfo.Identity: LimitTail] = [:]
        for file in recent where !Task.isCancelled {
            if let tail = limitTails[source]?[file.identity], tail.size == file.size, tail.modified == file.modified {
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
        limitTails[source] = tails
        let visible = cache[source]?.values.compactMap(\.codexLimits).max { $0.date < $1.date }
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
            let all = data.split(separator: 0x0A, omittingEmptySubsequences: false)
            let complete = all.dropLast().dropFirst(file.size > count ? 1 : 0)
            for line in complete.reversed() {
                if let reading = lines.parser.codexLimits(line) { return reading }
            }
            return nil
        }
    }

    /// Reads the newest logs first and hands out what is known so far, until a folder has been read once.
    func refresh(now: Date, calendar: Calendar, sources: [AgentSource] = [.codex, .claude],
                 progress: (@Sendable ([AgentSource: AgentSnapshot]) async -> Void)? = nil) async -> [AgentSource: AgentSnapshot] {
        var logs: [AgentSource: Logs] = [:]
        for source in sources where !Task.isCancelled { logs[source] = findLogs(of: source, now: now) }
        guard !Task.isCancelled else { return [:] }

        let first = progress == nil ? [] : sources.filter { !completed.contains($0) && !(logs[$0]?.unread.isEmpty ?? true) }
        var shown = ContinuousClock.now
        func show() async {
            await progress?(first.reduce(into: [:]) { $0[$1] = snapshot($1, logs[$1]!, among: sources, now: now, calendar: calendar) })
            shown = .now
        }
        if !first.isEmpty { await show() }

        var queue = logs.values.flatMap(\.unread.values).sorted { $0.file.modified < $1.file.modified }
        await withTaskGroup(of: Job.self) { group in
            for lines in (0..<Self.workers).map({ _ in AgentLineReader() }) {
                if let job = queue.popLast() { group.addTask(priority: .utility) { job.run(lines) } }
            }
            while let job = await group.next() {
                guard !Task.isCancelled else { continue }
                cache[job.source, default: [:]][job.file.identity] = job.state
                logs[job.source]?.unread[job.file.identity] = nil
                if job.hasFailed { logs[job.source]?.incomplete = true }
                hasNews = true
                if let next = queue.popLast(), let lines = job.lines { group.addTask(priority: .utility) { next.run(lines) } }
                if !first.isEmpty, .now - shown > .milliseconds(100) { await show() }
            }
        }
        saveIfDue(since: now.addingTimeInterval(-Self.reach))
        guard !Task.isCancelled else { return [:] }
        completed.formUnion(sources)
        for source in sources { stored?[source.tool] = nil }
        return logs.reduce(into: [:]) { $0[$1.key] = snapshot($1.key, $1.value, among: sources, now: now, calendar: calendar) }
    }

    private struct Job: Sendable {
        let source: AgentSource
        let file: AgentLogInfo
        var state: AgentLogState
        var hasFailed = false
        var lines: AgentLineReader?

        func run(_ lines: AgentLineReader) -> Self {
            var job = self
            job.hasFailed = (try? job.state.read(file, tool: source.tool, lines: lines)) == nil
            job.lines = lines
            return job
        }
    }

    private struct Logs {
        /// Oldest first.
        var files: [AgentLogInfo]
        var unread: [AgentLogInfo.Identity: Job] = [:]
        var isInstalled: Bool
        var incomplete: Bool
    }

    private func findLogs(of source: AgentSource, now: Date) -> Logs {
        let inventory = AgentLogInventory(root: paths[source], since: now.addingTimeInterval(-Self.reach))
        let files = inventory.files.sorted { ($0.modified, $0.url.path) < ($1.modified, $1.url.path) }
        var logs = Logs(files: files, isInstalled: inventory.exists || paths.executableDirectories.contains {
            FileManager.default.isExecutableFile(atPath: $0.appending(path: source.tool.executable).path)
        }, incomplete: inventory.incomplete)
        // A cancelled inventory is only a part of the files.
        guard !Task.isCancelled else { return logs }

        let active = Set(files.map(\.identity))
        cache[source] = cache[source]?.filter { inventory.incomplete || active.contains($0.key) }
        if stored == nil { stored = paths.tokenStore.map(AgentTokenStore.load) ?? [:] }
        for file in files {
            let state = cache[source]?[file.identity] ?? stored?[source.tool]?[file.identity.inode] ?? AgentLogState()
            if state.isCurrent(file) {
                cache[source, default: [:]][file.identity] = state
            } else {
                logs.unread[file.identity] = Job(source: source, file: file, state: state)
            }
        }

        // Names are not stored, and a first reading takes a while. The end of a log has both the name and the latest turn.
        var ends: [AgentLogInfo.Identity: AgentLogState] = [:]
        // The first look needs only what is going on now. The rest of the day follows with the next one.
        let named = completed.contains(source) ? AgentRun.recent : AgentRun.news
        for file in files where now.timeIntervalSince(file.modified) < named || file.identity == files.last?.identity {
            guard cache[source]?[file.identity].map({ $0.folder == nil }) ?? !completed.contains(source) else { continue }
            ends[file.identity] = tail(of: file, in: source)
        }
        tails[source] = ends
        return logs
    }

    private func recent(_ files: [AgentLogInfo], now: Date, within span: TimeInterval = AgentRun.recent) -> [AgentLogInfo] {
        files.filter { now.timeIntervalSince($0.modified) < span }
    }

    private func tail(of file: AgentLogInfo, in source: AgentSource) -> AgentLogState? {
        if var known = tails[source]?[file.identity], file.size < known.offset + 1 << 20,
           (try? known.read(file, tool: source.tool, lines: lines)) != nil { return known }
        return try? AgentLogState(tailOf: file, tool: source.tool, lines: lines)
    }

    private func state(of file: AgentLogInfo.Identity, in source: AgentSource) -> AgentLogState? {
        let end = tails[source]?[file]
        guard var state = cache[source]?[file] else { return end }
        if state.folder == nil, let end { (state.folder, state.session, state.verb) = (end.folder, end.session, end.verb) }
        return state
    }

    private func snapshot(_ source: AgentSource, _ logs: Logs, among sources: [AgentSource], now: Date, calendar: Calendar) -> AgentSnapshot {
        var snapshot = AgentSnapshot(availability: logs.isInstalled ? .ready : .missing, now: now)
        snapshot.incomplete = logs.incomplete
        if let latest = logs.files.last {
            let state = state(of: latest.identity, in: source)
            snapshot.session = AgentSession(modified: latest.modified, project: AgentFolder.start(of: state?.folder, log: latest.url, tool: source.tool).map(AgentFolder.name), verb: state?.verb ?? .thinking)
        }
        snapshot.runs = Self.runs(recent(logs.files, now: now), of: source) { state(of: $0, in: source) }

        let summaries = logs.files.compactMap { logs.unread[$0.identity] == nil ? cache[source]?[$0.identity] : nil }
        let unread = logs.unread.values.map(\.file.modified).max()
        if unread == nil, logs.incomplete, !summaries.contains(where: \.hasSummary) { snapshot.availability = .unreadable }
        snapshot.days = AgentDay.history(AgentUsage.counted(summaries.map { ((), $0) }, tool: source.tool).map(\.usage),
                                         now: now, calendar: calendar, unread: unread)
        switch source.tool {
        case .codex:
            snapshot.limits = (unread == nil ? summaries.compactMap(\.codexLimits).max { $0.date < $1.date }?.limits
                               : compactCodexLimits(in: logs.files, of: source)) ?? AgentLimits()
        case .claude:
            do {
                if let limits = try readClaudeLimits(of: source, among: sources) {
                    snapshot.limits = limits
                    if limits.fiveHour != nil || limits.weekly != nil, snapshot.availability == .missing {
                        snapshot.availability = .ready
                    }
                }
            } catch {
                snapshot.limitsUnreadable = true
            }
        }
        snapshot.spending = spending(source, logs, limit: snapshot.limits.fiveHour, now: now, calendar: calendar)
        return snapshot
    }

    /// nil while a log that counts is still being read, because shares would jump around.
    private func spending(_ source: AgentSource, _ logs: Logs, limit: AgentLimit?, now: Date, calendar: Calendar) -> AgentSpending? {
        let start = limit.flatMap { $0.evenPace(at: now, for: .fiveHour) == nil ? nil : $0.resetsAt.addingTimeInterval(-AgentLimitWindow.fiveHour.duration) }
        let since = start ?? calendar.startOfDay(for: now)
        let files = logs.files.filter { $0.modified >= since }
        guard !files.contains(where: { logs.unread[$0.identity] != nil }) else { return nil }
        let counts = AgentUsage.counted(files.compactMap { file in cache[source]?[file.identity].map { (file, $0) } }, tool: source.tool, since: since)
        var names: [AgentLogInfo.Identity: String?] = [:]
        return AgentSpending(since: since, isLimit: start != nil, tokens: counts.map { count in
            let file = count.log
            if names[file.identity] == nil {
                names[file.identity] = AgentFolder.start(of: state(of: file.identity, in: source)?.folder, log: file.url, tool: source.tool).map(AgentFolder.name)
            }
            return (names[file.identity] ?? nil, count.usage.tokens)
        })
    }

    private func saveIfDue(since oldest: Date) {
        guard hasNews, let url = paths.tokenStore, lastSave.map({ .now - $0 > .seconds(60) }) ?? true else { return }
        let read = cache.reduce(into: AgentTokenStore.Files()) { files, entry in
            for (file, state) in entry.value { files[entry.key.tool, default: [:]][file.inode] = state }
        }
        AgentTokenStore.save(read.merging(stored ?? [:]) { $0.merging($1) { read, _ in read } }, since: oldest, to: url)
        (hasNews, lastSave) = (false, .now)
    }

    private func readClaudeLimits(of source: AgentSource, among sources: [AgentSource]) throws -> AgentLimits? {
        let isOnly = sources.filter { $0.tool == .claude }.count == 1
        guard let file = AgentLogInfo(url: paths.claudeLimits(of: source, isOnly: isOnly)) else { return nil }
        guard file.size <= 16_384 else { throw CocoaError(.fileReadCorruptFile) }
        let handle = try file.open()
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 16_385), data.count <= 16_384 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return try lines.parser.claudeLimits(data)
    }
}
