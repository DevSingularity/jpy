import Foundation

struct AgentSessionID: Hashable, Sendable {
    var tool: AgentTool
    var session: String
}

struct AgentQuestion: Identifiable, Equatable {
    let id = UUID()
    /// nil when only a notification said that something waits.
    var call: String?
    /// Where it was asked. Parts of one session can work in different folders.
    var folder: String
    var since: Date
    /// The person went to the terminal. From then on jpy cannot tell whether it was answered.
    var isSeen = false
}

/// A session that reports through its hooks.
struct LiveSession: Identifiable, Equatable {
    enum Phase: Equatable { case ready, working, finished, failed }

    let id: AgentSessionID
    var folder: String
    var host: AgentHost
    var phase = Phase.ready
    var since: Date
    var questions: [AgentQuestion] = []
    var heard: Date

    /// The one to show: what nobody has seen comes first.
    var question: AgentQuestion? { questions.first { !$0.isSeen } ?? questions.first }

    var project: String? {
        let folder = question?.folder ?? folder
        let name = UntrustedText.name(URL(fileURLWithPath: folder).lastPathComponent)
        return folder.isEmpty || name.isEmpty || name == "/" ? nil : name
    }
}

/// Who runs, who waits and who is done. Every change comes in as an event.
struct AgentSessions {
    static let limit = 40
    static let staleAfter: TimeInterval = 12 * 3_600

    private(set) var all: [AgentSessionID: LiveSession] = [:]
    /// The hooks run side by side, so one from the last moments of a session can arrive after its end.
    private var ended: [AgentSessionID] = []

    var isEmpty: Bool { all.isEmpty }
    subscript(id: AgentSessionID) -> LiveSession? { all[id] }

    /// Sessions with a question nobody has seen, longest wait first.
    var waiting: [LiveSession] {
        all.values.filter { $0.question?.isSeen == false }
            .sorted { ($0.question!.since, $0.id.session) < ($1.question!.since, $1.id.session) }
    }

    /// True when something new waits for the person.
    mutating func apply(_ event: AgentEvent, now: Date) -> Bool {
        let id = event.id
        if event.kind == .sessionEnd {
            all[id] = nil
            ended = (ended.filter { $0 != id } + [id]).suffix(Self.limit)
            return false
        }
        if [.sessionStart, .prompt].contains(event.kind) { ended.removeAll { $0 == id } } else if ended.contains(id) { return false }
        let isNew = all[id] == nil
        var session = all[id] ?? LiveSession(id: id, folder: event.folder, host: event.host, since: now, heard: now)
        session.heard = now
        if !event.folder.isEmpty { session.folder = event.folder }
        if event.host.isKnown { session.host = event.host }
        var asks = false

        switch event.kind {
        case .sessionStart, .sessionEnd:
            break // Also sent while a turn is being compacted, so it says nothing about the state.
        case .prompt:
            session.enter(.working, at: now)
        case .permission:
            if session.phase != .working { session.enter(.working, at: now) }
            session.questions.append(AgentQuestion(call: event.call, folder: event.folder, since: now))
            asks = true
        case .notification:
            switch event.notification {
            case "permission_prompt", "elicitation_dialog", "elicitation_url_dialog":
                guard session.questions.isEmpty else { break }
                if session.phase != .working { session.enter(.working, at: now) }
                session.questions = [AgentQuestion(folder: event.folder, since: now)]
                asks = true
            case "elicitation_response", "elicitation_complete":
                session.questions.removeAll { $0.call == nil }
            case "idle_prompt" where session.phase == .working && session.questions.isEmpty:
                // An older Claude Code does not report an interrupted turn, only that it has been idle since.
                session.enter(.ready, at: now)
            default:
                break
            }
        case .toolDone, .toolFailed:
            if isNew { session.enter(.working, at: now) }
            // Two equal calls each need their own answer.
            let match = session.questions.first { $0.call != nil && $0.call == event.call }?.id
            session.questions.removeAll { $0.call == nil || $0.id == match }
        case .stop:
            // The turn goes on by itself when these are done.
            if !event.background.contains(where: ["subagent", "workflow"].contains) { session.enter(.finished, at: now) }
        case .stopFailure:
            session.enter(.failed, at: now)
        case .interrupt:
            session.enter(.ready, at: now)
        }
        // A tool that keeps asking must not fill the memory.
        session.questions = session.questions.suffix(Self.limit)
        all[id] = session
        prune(now: now)
        return asks
    }

    mutating func markSeen(_ id: AgentSessionID) {
        guard let count = all[id]?.questions.count else { return }
        for index in 0..<count { all[id]?.questions[index].isSeen = true }
    }

    mutating func processEnded(_ pid: pid_t) { all = all.filter { $0.value.host.owner != pid } }

    private mutating func prune(now: Date) {
        all = all.filter { now.timeIntervalSince($0.value.heard) <= Self.staleAfter }
        guard all.count > Self.limit else { return }
        for session in all.values.sorted(by: { $0.heard > $1.heard }).dropFirst(Self.limit) { all[session.id] = nil }
    }
}

private extension LiveSession {
    mutating func enter(_ phase: Phase, at now: Date) {
        self.phase = phase
        since = now
        questions = []
    }
}
