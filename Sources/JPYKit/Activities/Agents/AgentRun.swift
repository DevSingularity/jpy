import Foundation

/// What a log says about the turns of a session.
enum AgentTurnMark: Equatable, Sendable {
    case began, worked
    /// The final answer. Codex also notes how long the turn took.
    case answered(TimeInterval?)
    case stopped
}

struct AgentTurn: Equatable, Sendable {
    /// Never earlier than the log proves, so a duration can be too short but not too long.
    private(set) var start: Date
    private(set) var end: Date?
    private(set) var hasAnswer = false
    /// False when reading began in the middle of the turn.
    private(set) var isStartKnown = true

    init(_ mark: AgentTurnMark, at date: Date) {
        start = date
        isStartKnown = mark == .began
        absorb(mark, at: date)
    }

    init(start: Date, end: Date?, hasAnswer: Bool, isStartKnown: Bool) {
        (self.start, self.end, self.hasAnswer, self.isStartKnown) = (start, end, hasAnswer, isStartKnown)
    }

    mutating func absorb(_ mark: AgentTurnMark, at date: Date) {
        switch mark {
        case .began:
            self = Self(start: date)
        case .worked:
            if end != nil { self = Self(start: date) }
        case .answered(let seconds):
            if let seconds, seconds > 0, seconds < 366 * 86_400 { (start, isStartKnown) = (min(start, date.addingTimeInterval(-seconds)), true) }
            end = date
            hasAnswer = true
        case .stopped:
            end = date
            hasAnswer = false
        }
    }

    private init(start: Date) { self.start = start }
}

/// One session, as far as its log tells. A log cannot say that a tool waits for an answer, so neither does jpy.
struct AgentRun: Identifiable, Equatable, Sendable {
    /// No line for this long means quiet: a long command, a question, or nobody there.
    static let quietAfter: TimeInterval = 60
    static let recent: TimeInterval = 86_400
    /// How far back the closed notch looks, which only counts and tells what is done.
    static let news: TimeInterval = 3_600
    static let limit = 30

    let id: String
    let source: AgentSource
    var project: String?
    var turn: AgentTurn
    var lastWrite: Date
    /// Helpers keep their own logs and can go on after the final answer.
    var helperWrite: Date?
    var folder: String?
    /// The name the tool itself knows it by.
    var session: String?

    var tool: AgentTool { source.tool }

    /// Some lines are written after a turn, so after its end only helpers count.
    var lastActive: Date { max(turn.end ?? lastWrite, helperWrite ?? .distantPast) }

    var workingUntil: Date {
        turn.end != nil && helperWrite.map { $0 > turn.end! } != true ? .distantPast : lastActive.addingTimeInterval(Self.quietAfter)
    }

    /// For a terminal. nil when the log says too little, or something no terminal should get.
    var resumeCommand: String? {
        guard let folder, let place = Self.quoted(folder),
              let session, session.wholeMatch(of: #/[A-Za-z0-9][A-Za-z0-9-]{7,63}/#) != nil else { return nil }
        var command = "\(tool == .codex ? "codex resume" : "claude --resume") \(session)"
        if let account = source.folder {
            guard let account = Self.quoted(account) else { return nil }
            command = "\(tool == .codex ? "CODEX_HOME" : "CLAUDE_CONFIG_DIR")=\(account) \(command)"
        }
        return "cd \(place) && \(command)"
    }

    /// A full path as one word for a shell.
    static func quoted(_ path: String) -> String? {
        guard path.hasPrefix("/"), !path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return nil }
        // Literally, because a quote with an accent on it is another character for Swift but still a quote for the shell.
        return "'" + path.replacingOccurrences(of: "'", with: #"'\''"#, options: .literal) + "'"
    }

    func isWorking(at now: Date) -> Bool { now < workingUntil }

    func status(at now: Date) -> String {
        let isWorking = isWorking(at: now)
        let minutes = Int(max(0, now.timeIntervalSince(isWorking ? turn.start : lastActive)) / 60)
        let time = minutes < 1 || isWorking && !turn.isStartKnown ? nil : minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
        return [isWorking ? "Working" : "Quiet", time].compactMap { $0 }.joined(separator: " ")
    }

    /// Working ones first, then the latest.
    static func ordered(_ runs: [Self], at now: Date) -> [Self] {
        let shown = runs.filter { now.timeIntervalSince($0.lastActive) < recent }.sorted {
            let (a, b) = ($0.isWorking(at: now), $1.isWorking(at: now))
            if a != b { return a }
            let (first, second) = a ? ($0.turn.start, $1.turn.start) : ($0.lastActive, $1.lastActive)
            return first == second ? $0.id < $1.id : first > second
        }
        return Array(shown.prefix(limit))
    }
}

/// Speaks once about a turn that took more than a minute and ended with an answer.
struct AgentDoneNotices {
    static let worthSaying: TimeInterval = 60
    /// A session often goes on by itself right after an answer.
    static let settle: TimeInterval = 10

    private var listeningSince: Date?
    private var said: [String: Date] = [:]

    mutating func next(_ runs: [AgentRun], now: Date) -> AgentRun? {
        let since = listeningSince ?? now
        listeningSince = since
        let done = runs.first { run in
            guard run.turn.hasAnswer, let end = run.turn.end, end >= since, said[run.id] != run.turn.start else { return false }
            return end.timeIntervalSince(run.turn.start) > Self.worthSaying && !run.isWorking(at: now)
                && now.timeIntervalSince(run.lastActive) >= Self.settle
        }
        said = said.filter { id, _ in runs.contains { $0.id == id } }
        if let done { said[done.id] = done.turn.start }
        return done
    }
}

enum AgentAlert: Equatable {
    case limit(LimitAlert)
    case done(String, project: String?)

    var event: HUDEvent {
        switch self {
        case .limit(let alert): alert.event
        case .done(let title, let project):
            HUDEvent(kind: .limit, symbol: "checkmark.circle.fill", tint: Theme.violet, level: nil,
                     text: "\(project.map { UntrustedText.name($0, limit: 14) } ?? title) done")
        }
    }
}
