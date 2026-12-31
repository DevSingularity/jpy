import AppKit
import Observation

/// The shortcuts on this Mac and those that run now, the same for Search and Tools.
@MainActor @Observable
final class AppleShortcuts {
    enum Listing { case unread, loading, ready, failed }

    struct Run {
        let startedAt: ContinuousClock.Instant
        var isStopping = false
        fileprivate let task: Task<Void, Never>
    }

    struct Result: Equatable {
        var text: String
        var works: Bool
    }

    private(set) var all: [AppleShortcut] = []
    private(set) var listing = Listing.unread
    /// By identifier, as is `results`.
    private(set) var runs: [String: Run] = [:]
    /// How the last run of each went, until nobody looks any more.
    private(set) var results: [String: Result] = [:]

    /// Says beside the camera how one went.
    @ObservationIgnored var say: (AppleShortcut, Result) -> Void = { _, _ in }
    /// The list was read again, and one may have a new name.
    @ObservationIgnored var wasRead: () -> Void = {}
    @ObservationIgnored private let program: ShortcutsProgram
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    init(program: ShortcutsProgram = ShortcutsProgram()) { self.program = program }

    /// Reads the list once, for whoever needs it now. What was read before stays until then.
    func load() async {
        guard !isDemo else { return }
        if reading == nil {
            if all.isEmpty { listing = .loading }
            reading = Task {
                let found = await program.list()
                reading = nil
                listing = found == nil ? .failed : .ready
                if let found, found != all { all = found }
                if found != nil { wasRead() }
            }
        }
        await reading?.value
    }

    func isRunning(_ shortcut: AppleShortcut) -> Bool { runs[shortcut.id] != nil }

    /// Only once somebody has read the list, or nobody could know.
    func isGone(_ shortcut: AppleShortcut) -> Bool { listing == .ready && !all.contains { $0.id == shortcut.id } }

    func run(_ shortcut: AppleShortcut) {
        guard !isDemo, !isRunning(shortcut) else { return }
        results[shortcut.id] = nil
        runs[shortcut.id] = Run(startedAt: .now, task: Task { [program] in
            let outcome = await program.run(shortcut)
            runs[shortcut.id] = nil
            switch outcome {
            case .stopped: results[shortcut.id] = Result(text: "Stopped", works: true)
            case .done(let answer): finish(shortcut, Result(text: answer ?? "Done", works: true))
            case .failed:
                finish(shortcut, Result(text: "Could not finish", works: false))
                // Perhaps because somebody deleted it.
                await load()
            }
        })
    }

    private func finish(_ shortcut: AppleShortcut, _ result: Result) {
        results[shortcut.id] = result
        say(shortcut, result)
    }

    func stop(_ shortcut: AppleShortcut) {
        guard let run = runs[shortcut.id], !run.isStopping else { return }
        runs[shortcut.id]?.isStopping = true
        run.task.cancel()
    }

    /// For one button that does both. The second click of a double click does not stop what the first one started.
    func toggle(_ shortcut: AppleShortcut) {
        guard let run = runs[shortcut.id] else { return self.run(shortcut) }
        if run.startedAt.duration(to: .now) > .milliseconds(500) { stop(shortcut) }
    }

    func forgetResults() { if !results.isEmpty { results = [:] } }

    func openApp() {
        guard !isDemo else { return }
        NSWorkspace.shared.openApplication(at: URL(filePath: AppleShortcut.app), configuration: .init())
    }

    // MARK: Demo

    func loadDemo() { (isDemo, all, listing) = (true, AppleShortcut.demo, .ready) }

    enum DemoState { case running, answered, failed, gone, empty, unreadable, loading }

    func showDemo(_ state: DemoState, _ shortcut: AppleShortcut = .demo[0]) {
        switch state {
        case .running: runs[shortcut.id] = Run(startedAt: .now, task: Task {})
        case .answered: results[shortcut.id] = Result(text: "3 pictures", works: true)
        case .failed: results[shortcut.id] = Result(text: "Could not finish", works: false)
        case .gone: all.removeAll { $0.id == shortcut.id }
        case .empty: all = []
        case .unreadable: (all, listing) = ([], .failed)
        case .loading: (all, listing) = ([], .loading)
        }
    }
}

extension HUDEvent {
    init(_ shortcut: AppleShortcut, _ result: AppleShortcuts.Result) {
        // Next to a long answer the name gives way, or the notice covers half the menu bar.
        let limit = min(24, max(14, 44 - result.text.count))
        let name = shortcut.name.count > limit ? shortcut.name.prefix(limit - 1).trimmingCharacters(in: .whitespaces) + "…" : shortcut.name
        self.init(kind: .paste, symbol: result.works ? "checkmark.circle.fill" : "exclamationmark.circle.fill", tint: result.works ? Theme.green : Theme.orange, text: result.text, leading: name)
    }
}
