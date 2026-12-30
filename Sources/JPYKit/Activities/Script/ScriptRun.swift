import Foundation
import Observation

/// One saved command that is kept current.
@MainActor @Observable
final class ScriptRun {
    let source: String
    private(set) var output: ScriptOutput?
    private(set) var isRunning = false
    @ObservationIgnored private let runner: ScriptRunner
    @ObservationIgnored private var minutes: Int?
    @ObservationIgnored private var started: ContinuousClock.Instant?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(source: String, runner: ScriptRunner) {
        (self.source, self.runner) = (source, runner)
    }

    /// Waits for what is left of the interval when it ran a moment ago.
    func follow(every minutes: Int) {
        if minutes != self.minutes { begin(every: minutes) }
    }

    func runAgain() {
        guard let minutes, !isRunning else { return }
        started = nil
        begin(every: minutes)
    }

    func stop() {
        // Without its answer it has not run.
        if isRunning { started = nil }
        work?.cancel()
        (minutes, isRunning) = (nil, false)
    }

    private func begin(every minutes: Int) {
        stop()
        self.minutes = minutes
        let interval = Duration.seconds(minutes * 60)
        work = Task { [weak self, earlier = work] in
            // The same command never runs twice at once.
            await earlier?.value
            while !Task.isCancelled {
                if let due = self?.started?.advanced(by: interval), due > .now {
                    try? await Task.sleep(until: due, tolerance: interval / 20, clock: .continuous)
                } else {
                    await self?.run()
                }
            }
        }
    }

    private func run() async {
        (isRunning, started) = (true, .now)
        let output = await runner.run(source)
        guard !Task.isCancelled else { return }
        (self.output, isRunning) = (output, false)
    }
}
