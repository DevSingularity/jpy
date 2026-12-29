import Foundation

struct AgentSessionID: Hashable, Sendable {
    var tool: AgentTool
    var session: String
}

struct AgentQuestion: Identifiable, Equatable {
    let id: UUID
    /// nil when only a notification said that something waits.
    var request: AgentRequest?
    var since: Date
    /// The hook that waits for an answer from the notch. nil once only the terminal can answer.
    var connection: Int?
    var until: Date?
    /// The person went to the terminal for it, so the closed notch can rest.
    var isSeen = false

    var canAnswer: Bool { connection != nil && request?.canAnswer == true }
}

struct LiveSession: Identifiable, Equatable {
    enum Phase: Equatable { case ready, working, finished, failed }
    enum State: Equatable { case ready, working, waiting, finished, failed }

    let id: AgentSessionID
    var folder: String
    var host: AgentHost
    var phase = Phase.ready
    var since: Date
    var questions: [AgentQuestion] = []
    var waited: TimeInterval = 0
    var heard: Date

    var state: State {
        if !questions.isEmpty { return .waiting }
        return switch phase {
        case .ready: .ready
        case .working: .working
        case .finished: .finished
        case .failed: .failed
        }
    }

    var stateSince: Date { questions.first?.since ?? since }

    var project: String {
        let name = UntrustedText.name(URL(fileURLWithPath: folder).lastPathComponent)
        return folder.isEmpty || name.isEmpty || name == "/" ? id.tool.title : name
    }
}

/// Who runs, who waits and who is done. Every change comes in as an event.
struct AgentSessions {
    enum Effect: Equatable {
        case waiting(AgentSessionID)
        case finished(LiveSession, worked: TimeInterval)
        /// The hook behind this connection no longer has to wait.
        case release(Int)
    }

    static let limit = 40
    static let staleAfter: TimeInterval = 12 * 3_600

    private var sessions: [AgentSessionID: LiveSession] = [:]

    init(_ sessions: [LiveSession] = []) {
        self.sessions = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
    }

    var isEmpty: Bool { sessions.isEmpty }
    subscript(id: AgentSessionID) -> LiveSession? { sessions[id] }

    /// Waiting ones first, longest wait on top. Then what works, then what is done, newest first.
    var ordered: [LiveSession] {
        func rank(_ state: LiveSession.State) -> Int {
            switch state {
            case .waiting: 0
            case .working: 1
            case .finished, .failed: 2
            case .ready: 3
            }
        }
        return sessions.values.sorted {
            let (a, b) = (rank($0.state), rank($1.state))
            if a != b { return a < b }
            if $0.stateSince != $1.stateSince { return a == 0 ? $0.stateSince < $1.stateSince : $0.stateSince > $1.stateSince }
            return $0.id.session < $1.id.session
        }
    }

    /// Oldest first, so a new question never takes the place of the one being read.
    var questions: [(session: LiveSession, question: AgentQuestion)] {
        sessions.values.flatMap { session in session.questions.map { (session, $0) } }
            .sorted { ($0.1.since, $0.1.id.uuidString) < ($1.1.since, $1.1.id.uuidString) }
    }

    mutating func apply(_ event: AgentEvent, connection: Int? = nil, until: Date? = nil, now: Date) -> [Effect] {
        let id = event.id
        if event.kind == .sessionEnd { return remove([id]) }
        var session = sessions[id] ?? LiveSession(id: id, folder: event.folder, host: event.host, since: now, heard: now)
        let isNew = sessions[id] == nil
        session.heard = now
        if !event.folder.isEmpty { session.folder = event.folder }
        if event.host.isKnown { session.host = event.host }
        var effects: [Effect] = []

        switch event.kind {
        case .sessionStart, .sessionEnd:
            break // Also sent while a turn is being compacted, so it says nothing about the state.
        case .prompt:
            effects = session.drop(now: now) { _ in true }
            session.begin(at: now)
        case .permission:
            if session.phase != .working { session.begin(at: now) }
            session.questions.append(AgentQuestion(id: UUID(), request: event.request, since: now, connection: connection, until: until))
            effects = [.waiting(id)]
        case .notification:
            switch event.notification {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog":
                guard session.questions.isEmpty else { break }
                if session.phase != .working { session.begin(at: now) }
                session.questions = [AgentQuestion(id: UUID(), since: now)]
                effects = [.waiting(id)]
            case "elicitation_response", "elicitation_complete":
                effects = session.drop(now: now) { $0.request == nil }
            case "idle_prompt" where session.phase == .working && session.questions.isEmpty:
                // An older Claude Code does not report an interrupted turn, only that it has been idle since.
                session.phase = .ready
                session.since = now
            default:
                break
            }
        case .toolDone, .toolFailed:
            if isNew { session.begin(at: now) }
            let key = event.request?.key
            // Two equal calls each need their own answer.
            let match = session.questions.first { $0.request != nil && $0.request?.key == key }?.id
            effects = session.drop(now: now) { $0.request == nil || $0.id == match }
        case .stop:
            // The turn goes on by itself when these are done.
            if event.background.contains(where: ["subagent", "workflow"].contains) { break }
            effects = session.finish(.finished, isNew: isNew, now: now)
        case .stopFailure:
            effects = session.finish(.failed, isNew: isNew, now: now)
        case .interrupt:
            effects = session.drop(now: now) { _ in true }
            session.phase = .ready
            session.since = now
        }
        sessions[id] = session
        return effects + prune(now: now)
    }

    /// The question is settled: answered here, answered in the terminal, or dismissed.
    mutating func settle(_ question: UUID, now: Date) -> [Effect] {
        update(question) { $0.drop(now: now) { $0.id == question } }
    }

    /// A hook that goes while there is time was settled another way. One that ran out of time leaves the question to the terminal.
    mutating func hookLeft(_ connection: Int, wasWaiting: Bool, now: Date) {
        guard let question = questions.first(where: { $0.question.connection == connection })?.question else { return }
        let isSettled = wasWaiting && question.until.map { now < $0 } ?? true
        _ = isSettled ? settle(question.id, now: now) : handOver(question.id)
    }

    /// From here on only the terminal can answer.
    mutating func handOver(_ question: UUID, seen: Bool = false) -> [Effect] {
        update(question) { session in
            guard let index = session.questions.firstIndex(where: { $0.id == question }) else { return [] }
            let connection = session.questions[index].connection
            session.questions[index].connection = nil
            session.questions[index].until = nil
            if seen { session.questions[index].isSeen = true }
            return connection.map { [.release($0)] } ?? []
        }
    }

    mutating func processEnded(_ pid: pid_t) -> [Effect] {
        remove(sessions.values.filter { $0.host.owner == pid }.map(\.id))
    }

    private mutating func update(_ question: UUID, _ change: (inout LiveSession) -> [Effect]) -> [Effect] {
        guard var session = sessions.values.first(where: { $0.questions.contains { $0.id == question } }) else { return [] }
        let effects = change(&session)
        sessions[session.id] = session
        return effects
    }

    private mutating func remove(_ ids: [AgentSessionID]) -> [Effect] {
        ids.flatMap { sessions.removeValue(forKey: $0)?.questions.compactMap(\.connection).map(Effect.release) ?? [] }
    }

    private mutating func prune(now: Date) -> [Effect] {
        let stale = sessions.values.filter { now.timeIntervalSince($0.heard) > Self.staleAfter }.map(\.id)
        let extra = ordered.dropFirst(Self.limit).map(\.id)
        return remove(Array(Set(stale + extra)))
    }
}

private extension LiveSession {
    mutating func begin(at now: Date) {
        phase = .working
        since = now
        waited = 0
    }

    mutating func drop(now: Date, _ isSettled: (AgentQuestion) -> Bool) -> [AgentSessions.Effect] {
        guard let first = questions.first?.since else { return [] }
        let settled = questions.filter(isSettled)
        questions.removeAll(where: isSettled)
        if questions.isEmpty { waited += now.timeIntervalSince(first) }
        return settled.compactMap { $0.connection.map(AgentSessions.Effect.release) }
    }

    mutating func finish(_ phase: Phase, isNew: Bool, now: Date) -> [AgentSessions.Effect] {
        var effects = drop(now: now) { _ in true }
        let worked = self.phase == .working && !isNew ? now.timeIntervalSince(since) - waited : 0
        self.phase = phase
        since = now
        effects.append(.finished(self, worked: worked))
        return effects
    }
}
