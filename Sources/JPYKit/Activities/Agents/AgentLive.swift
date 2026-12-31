import AppKit
import Observation

/// Live sessions of the coding tools, heard from their hooks. jpy only watches: answers are given in the terminal.
@MainActor @Observable
final class AgentLive {
    /// What touches the rest of the Mac, so tests can stand in for it.
    struct Surroundings {
        var frontApp: @MainActor () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        var appOf: @MainActor (AgentHost) -> pid_t? = { $0.app?.processIdentifier }
        /// False when there is no terminal to show.
        var show: @MainActor (AgentHost) -> Bool = { $0.show() }
        var playSound: @MainActor () -> Void = { NSSound(named: "Tink")?.play() }
    }

    private(set) var sessions = AgentSessions()
    /// Set when jpy cannot listen, in words for Settings.
    private(set) var problem: String?
    private(set) var isListening = false

    @ObservationIgnored let helper: AgentHelper
    @ObservationIgnored private let surroundings: Surroundings
    @ObservationIgnored private var socket: AgentSocket?
    @ObservationIgnored private var exits: [pid_t: DispatchSourceProcess] = [:]
    @ObservationIgnored private var activation: NSObjectProtocol?
    @ObservationIgnored var options: () -> AgentsOptions = { AgentsOptions() }

    init(helper: AgentHelper = .standard, surroundings: Surroundings = Surroundings()) {
        self.helper = helper
        self.surroundings = surroundings
    }

    var shown: [LiveSession] {
        let tools = options().orderedTools
        return sessions.all.values.filter { tools.contains($0.id.tool) }
    }

    /// Sessions that wait for the person, longest wait first.
    var waiting: [LiveSession] {
        let tools = options().orderedTools
        return sessions.waiting.filter { tools.contains($0.id.tool) }
    }

    var compact: CompactItem? {
        guard options().showsWaiting, let first = waiting.first else { return nil }
        let name = (options().showsProject ? first.project : nil) ?? first.id.tool.title
        return CompactItem(activity: .agents, symbol: "hand.raised.fill", tint: Theme.orange, text: "waiting",
                           leading: UntrustedText.name(name, limit: 12), needsAttention: true, spoken: "\(name) waits for you")
    }

    // MARK: Listening

    func start() {
        guard socket == nil else { return }
        // The main queue keeps their order, which separate tasks would not promise.
        let socket = AgentSocket(path: helper.socket.path) { [weak self] event in
            // One can still be on its way here when jpy stops listening, and nobody would take it off the list again.
            DispatchQueue.main.async { MainActor.assumeIsolated { if self?.isListening == true { self?.receive(event) } } }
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
            problem = "Could not prepare jpy’s private folder. Your tools go on as usual."
        }
    }

    func stop() {
        guard socket != nil else { return problem = nil }
        socket?.stop()
        socket = nil
        // Works only once the script is gone too.
        rmdir(helper.folder.path)
        isListening = false
        problem = nil
        exits.values.forEach { $0.cancel() }
        exits = [:]
        sessions = AgentSessions()
        syncActivation()
    }

    func receive(_ event: AgentEvent, now: Date = .now) {
        let asks = sessions.apply(event, now: now)
        watch(event.host.owner)
        if asks {
            if let front = surroundings.frontApp(), front == surroundings.appOf(event.host) {
                sessions.markSeen(event.id)
            } else if options().showsWaiting, options().playsSound, options().orderedTools.contains(event.tool) {
                surroundings.playSound()
            }
        }
        syncActivation()
    }

    /// Goes to the terminal, which is where questions are answered.
    @discardableResult
    func show(_ id: AgentSessionID) -> Bool {
        guard let session = sessions[id] else { return false }
        markSeen(id)
        return surroundings.show(session.host)
    }

    func markSeen(_ id: AgentSessionID) {
        sessions.markSeen(id)
        syncActivation()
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
                self.sessions.processEnded(pid)
                self.syncActivation()
            }
        }
        exits[pid] = source
        source.resume()
    }

    /// Follows app switches only while something waits.
    private func syncActivation() {
        let center = NSWorkspace.shared.notificationCenter
        if sessions.waiting.isEmpty {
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
        for session in sessions.waiting where surroundings.appOf(session.host) == pid { sessions.markSeen(session.id) }
        syncActivation()
    }
}
