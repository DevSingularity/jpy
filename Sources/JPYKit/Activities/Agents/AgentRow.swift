import SwiftUI

/// One line of the list. Hooks know more than logs, so a session that reports through them is shown that way.
struct AgentRow: Identifiable, Equatable {
    enum State: Equatable {
        case waiting
        /// Somebody went to the terminal, and jpy cannot tell whether they answered.
        case asked
        case working, ready, done, stopped
        /// All a log can say about a session that no longer writes.
        case quiet
    }

    static let limit = 30

    let id: AgentSessionID
    var project: String?
    /// The login it belongs to. Hooks do not say it.
    var source: AgentSource?
    /// Where it was started.
    var folder: String?
    /// Goes on with it in a terminal. nil while it is open somewhere, because two at once would mix it up.
    var resumeCommand: String?
    var state: State
    var since: Date
    /// jpy knows which terminal it runs in.
    var isLive = false
    /// A log read from its end can start in the middle of a turn.
    var isSinceKnown = true

    init(_ run: AgentRun, at now: Date) {
        id = run.sessionID
        project = run.project
        source = run.source
        folder = run.folder
        let isWorking = run.isWorking(at: now)
        resumeCommand = isWorking ? nil : run.resumeCommand
        state = isWorking ? .working : .quiet
        since = isWorking ? run.turn.start : run.lastActive
        isSinceKnown = !isWorking || run.turn.isStartKnown
    }

    init(_ session: LiveSession, run: AgentRun? = nil) {
        id = session.id
        project = session.project
        source = run?.source
        folder = run?.folder ?? (AgentRun.quoted(session.folder) == nil ? nil : session.folder)
        isLive = true
        if let question = session.question {
            (state, since) = (question.isSeen ? .asked : .waiting, question.since)
        } else {
            state = switch session.phase {
            case .ready: .ready
            case .working: .working
            case .finished: .done
            case .failed: .stopped
            }
            since = session.since
        }
    }

    /// Every session once: waiting ones first, longest wait on top, then what works, then the latest.
    static func list(_ runs: [AgentRun], live: [LiveSession], at now: Date) -> [Self] {
        // A copied folder has the same session twice.
        let logs = Dictionary(runs.map { ($0.sessionID, $0) }) { $0.lastWrite < $1.lastWrite ? $1 : $0 }
        let known = Set(live.map(\.id))
        let logged = AgentRun.ordered(logs.values.filter { !known.contains($0.sessionID) }, at: now).map { Self($0, at: now) }
        let heard = live.map { Self($0, run: logs[$0.id]) }.filter { $0.rank < 3 || now.timeIntervalSince($0.since) < AgentRun.recent }
        let all = (heard + logged).sorted {
            if $0.rank != $1.rank { return $0.rank < $1.rank }
            if $0.since != $1.since { return $0.rank < 2 ? $0.since < $1.since : $0.since > $1.since }
            return $0.id.session < $1.id.session
        }
        return Array(all.prefix(limit))
    }

    private var rank: Int {
        switch state {
        case .waiting: 0
        case .asked: 1
        case .working: 2
        case .ready, .done, .stopped, .quiet: 3
        }
    }

    func status(at now: Date) -> String {
        let time = isSinceKnown ? AgentDuration.text(from: since, to: now) : nil
        return [state.title, time.map { state == .asked ? "\($0) ago" : $0 }].compactMap { $0 }.joined(separator: " ")
    }
}

enum AgentDuration {
    /// nil within the first minute.
    static func text(from start: Date, to now: Date) -> String? {
        let minutes = Int(max(0, now.timeIntervalSince(start)) / 60)
        return minutes < 1 ? nil : minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }
}

extension AgentRow.State {
    var title: String {
        switch self {
        case .waiting: "Waiting"
        case .asked: "Asked"
        case .working: "Working"
        case .ready: "Ready"
        case .done: "Done"
        case .stopped: "Stopped"
        case .quiet: "Quiet"
        }
    }

    var help: String {
        switch self {
        case .waiting: "It asked something. Answer in the terminal."
        case .asked: "It asked something. jpy can’t tell whether it was answered until it goes on."
        case .working: "It is working."
        case .ready: "It waits for your next message."
        case .done: "It finished its last turn."
        case .stopped: "An error ended its last turn."
        case .quiet: "Nothing new in its log. It may be done, run a long command or wait for you."
        }
    }

    var symbol: String? {
        switch self {
        case .waiting: "hand.raised.fill"
        case .stopped: "exclamationmark.triangle.fill"
        default: nil
        }
    }

    var isActive: Bool { self == .waiting || self == .working }
}
