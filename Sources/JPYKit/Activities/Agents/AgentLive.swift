import AppKit
import Observation

/// Live sessions of the coding tools: hears from their hooks and answers for the person.
@MainActor @Observable
final class AgentLive {
    /// What touches the rest of the Mac, so tests can stand in for it.
    struct Surroundings {
        var frontApp: @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        var appOf: @MainActor (AgentHost) -> pid_t? = { $0.app?.processIdentifier }
        var show: @MainActor (AgentHost) -> Void = { $0.show() }
        var playSound: @MainActor () -> Void = { NSSound(named: "Tink")?.play() }
    }

    private(set) var sessions = AgentSessions()
    /// Set when jpy cannot listen, in words for Settings.
    private(set) var problem: String?
    private(set) var isListening = false

    @ObservationIgnored let helper: AgentHelper
    @ObservationIgnored private let surroundings: Surroundings
    @ObservationIgnored private var socket: AgentSocket?
    @ObservationIgnored private var holds: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var exits: [pid_t: DispatchSourceProcess] = [:]
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored var options: () -> AgentsOptions = { AgentsOptions() }
    @ObservationIgnored var announce: (AgentAlert) -> Void = { _ in }

    init(helper: AgentHelper = .standard, surroundings: Surroundings = Surroundings()) {
        self.helper = helper
        self.surroundings = surroundings
    }

    var shown: [LiveSession] {
        let tools = options().orderedTools
        return sessions.ordered.filter { tools.contains($0.id.tool) }
    }

    var questions: [(session: LiveSession, question: AgentQuestion)] {
        let tools = options().orderedTools
        return sessions.questions.filter { tools.contains($0.session.id.tool) }
    }

    var compact: CompactItem? {
        guard options().showsWaiting, let first = questions.first(where: { !$0.question.isSeen }) else { return nil }
        let name = options().showsProject ? first.session.project : first.session.id.tool.title
        return CompactItem(activity: .agents, symbol: "hand.raised.fill", tint: Theme.orange, text: "waiting",
                           leading: UntrustedText.name(name, limit: 12), needsAttention: true)
    }

    // MARK: Listening

    func start() {
        guard socket == nil else { return }
        // The main queue keeps their order, which separate tasks would not promise.
        let socket = AgentSocket(path: helper.socket.path) { [weak self] event, connection in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(event, connection: connection) } }
        } left: { [weak self] connection, wasWaiting in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.hookLeft(connection, wasWaiting: wasWaiting) } }
        }
        do {
            try helper.install()
            try socket.start()
            self.socket = socket
            isListening = true
            problem = nil
        } catch POSIXError.EADDRINUSE {
            problem = "Another copy of jpy is already following your sessions."
        } catch {
            problem = "jpy could not prepare its private folder. Your tools go on as usual."
        }
    }

    /// Hooks that still wait lose their connection, and the terminal asks.
    func stop() {
        guard socket != nil else { return problem = nil }
        socket?.stop()
        socket = nil
        isListening = false
        problem = nil
        holds.values.forEach { $0.cancel() }
        exits.values.forEach { $0.cancel() }
        holds = [:]
        exits = [:]
        sessions = AgentSessions()
        syncActivation()
    }

    func loadDemo(_ sessions: [LiveSession]) { self.sessions = AgentSessions(sessions) }

    func receive(_ event: AgentEvent, connection: Int, now: Date = .now) {
        let seconds = event.kind == .permission ? holdSeconds(for: event) : nil
        let effects = sessions.apply(event, connection: seconds == nil ? nil : connection,
                                     until: seconds.map { now.addingTimeInterval(Double($0)) }, now: now)
        if let seconds {
            socket?.reply(.hold(seconds), to: connection)
            holds[connection] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled else { return }
                self?.handOver(connection)
            }
        } else {
            socket?.reply(.noted, to: connection)
        }
        watch(event.host.owner)
        run(effects)
    }

    // MARK: Answers

    func answer(_ question: AgentQuestion, allow: Bool) {
        guard question.canAnswer, let connection = question.connection,
              sessions.questions.contains(where: { $0.question.id == question.id && $0.question.connection == connection }) else { return }
        socket?.reply(allow ? .allow : .deny, to: connection)
        run(sessions.settle(question.id, now: .now))
    }

    func dismiss(_ question: AgentQuestion) { run(sessions.settle(question.id, now: .now)) }

    /// Going to the terminal means answering there, so nothing holds it back any longer.
    func show(_ session: LiveSession) {
        session.questions.forEach { run(sessions.handOver($0.id, seen: true)) }
        surroundings.show(session.host)
    }

    private func holdSeconds(for event: AgentEvent) -> Int? {
        let options = options()
        guard options.answerSeconds > 0, options.orderedTools.contains(event.tool), event.request?.canAnswer == true else { return nil }
        if options.leavesFrontTerminal, let front = surroundings.frontApp(), front == surroundings.appOf(event.host) { return nil }
        return min(options.answerSeconds, 60)
    }

    private func handOver(_ connection: Int) {
        guard let question = sessions.questions.first(where: { $0.question.connection == connection })?.question else { return }
        run(sessions.handOver(question.id))
    }

    private func hookLeft(_ connection: Int, wasWaiting: Bool) {
        sessions.hookLeft(connection, wasWaiting: wasWaiting, now: .now)
        run([.release(connection)])
    }

    private func run(_ effects: [AgentSessions.Effect]) {
        for effect in effects {
            switch effect {
            case .release(let connection):
                holds.removeValue(forKey: connection)?.cancel()
                socket?.reply(nil, to: connection)
            case .waiting(let id):
                if options().showsWaiting, options().orderedTools.contains(id.tool) { playSound() }
            case .finished(let session, let worked):
                guard options().announcesFinish, options().orderedTools.contains(session.id.tool), worked > 60, compact == nil else { continue }
                let name = options().showsProject ? session.project : session.id.tool.title
                announce(.finished(UntrustedText.name(name, limit: 14), failed: session.phase == .failed))
                playSound()
            }
        }
        syncActivation()
    }

    private func playSound() {
        if options().playsSound { surroundings.playSound() }
    }

    // MARK: Around the sessions

    /// A closed window sends no goodbye, so the end of the process counts too.
    private func watch(_ pid: pid_t?) {
        guard let pid, exits[pid] == nil else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.exits.removeValue(forKey: pid)?.cancel()
                self.run(self.sessions.processEnded(pid))
            }
        }
        exits[pid] = source
        source.resume()
    }

    /// Someone who switches to the terminal by hand wants the question there at once.
    private func syncActivation() {
        let center = NSWorkspace.shared.notificationCenter
        if holds.isEmpty {
            activation.map(center.removeObserver)
            activation = nil
        } else if activation == nil {
            activation = center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let pid = app?.processIdentifier else { return }
                MainActor.assumeIsolated { self?.appCameToFront(pid) }
            }
        }
    }

    func appCameToFront(_ pid: pid_t) {
        guard options().leavesFrontTerminal else { return }
        for (session, question) in sessions.questions where question.connection != nil && surroundings.appOf(session.host) == pid {
            run(sessions.handOver(question.id))
        }
    }
}
