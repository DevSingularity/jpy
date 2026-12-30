import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class ScriptModel: ActivityModel {
    private struct CommandKey: Equatable {
        let id: UUID
        let source: String
    }

    private struct Plan: Equatable {
        let command: CommandKey
        let minutes: Int
    }

    private static let legacyID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    private let preferences: Preferences
    private let runner: ScriptRunner
    @ObservationIgnored var openSettings: () -> Void = {}
    private var isDemo = false
    private var result: ScriptOutput?
    private var resultKey: CommandKey?
    private(set) var isRunning = false
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var active = false
    @ObservationIgnored private var observer = UUID()
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var plan: Plan?
    @ObservationIgnored private var lastCommand: CommandKey?
    @ObservationIgnored private var lastStart: ContinuousClock.Instant?
    @ObservationIgnored private var work: Task<Void, Never>?

    convenience init(preferences: Preferences) {
        self.init(preferences: preferences, runner: ScriptRunner())
    }

    init(preferences: Preferences, runner: ScriptRunner) {
        self.preferences = preferences
        self.runner = runner
    }

    var options: ScriptOptions { preferences.values.scriptOptions }

    var commands: [ScriptCommand] {
        if let commands = options.commands { return commands }
        let source = preferences.values.scriptCommand
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return isDemo ? [ScriptCommand(id: Self.legacyID, name: "Disk space", command: "")] : []
        }
        return [ScriptCommand(id: Self.legacyID, name: "Command", command: source)]
    }

    var selection: ScriptCommand? {
        commands.first { $0.id == options.selectedID } ?? commands.first
    }

    var title: String { selection?.title ?? (isDemo ? "Disk space" : "Script") }

    var minutes: Int { min(max(options.minutes ?? preferences.values.scriptMinutes, 1), 1_440) }

    private var key: CommandKey? {
        guard let selection, !selection.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return CommandKey(id: selection.id, source: selection.command)
    }

    var output: ScriptOutput? { isDemo || key == resultKey ? result : nil }

    var tint: Color {
        guard let output, options.colorsByExitStatus, !output.status.succeeded else { return ActivityID.script.tint }
        return Theme.red
    }

    var compact: CompactItem? {
        guard isDemo || preferences.values.showsWhileClosed(.script), let output else { return nil }
        let showsOutput = options.closed == .output && !output.hero.isEmpty
        let line = showsOutput ? output.hero : output.status.title
        let compact = showsOutput ? short(line) : output.status.compactTitle
        let progress = showsOutput ? output.gauge : nil
        return CompactItem(activity: .script, symbol: ActivityID.script.symbol, tint: tint, text: compact,
                           progress: progress, leading: progress == nil ? short(title) : nil,
                           spoken: "\(title), \(line)")
    }

    private func short(_ text: String) -> String {
        text.count > 8 ? String(text.prefix(7)) + "…" : text
    }

    func save(_ command: ScriptCommand) {
        guard !command.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var list = commands
        if let index = list.firstIndex(where: { $0.id == command.id }) {
            list[index] = command
        } else {
            list.append(command)
        }
        var options = options
        options.commands = list
        options.selectedID = command.id
        preferences.values.scriptOptions = options
    }

    func remove(_ id: UUID) {
        var options = options
        let remaining = commands.filter { $0.id != id }
        options.commands = remaining
        if options.selectedID == id { options.selectedID = remaining.first?.id }
        preferences.values.scriptOptions = options
    }

    func start() {
        guard !isDemo, !active else { return }
        active = true
        observe(observer)
        reconcile()
    }

    func stop() {
        active = false
        visible = false
        observer = UUID()
        cancel()
    }

    func setVisible(_ visible: Bool) {
        if visible, !active { start() }
        self.visible = visible
        reconcile()
    }

    func loadDemo() {
        stop()
        isDemo = true
        result = .demo
    }

    func runAgain() {
        guard !isDemo, active, visible, !isRunning, let key else { return }
        cancel()
        let next = Plan(command: key, minutes: minutes)
        plan = next
        run(next, immediately: true)
    }

    private var eligible: Bool { !isDemo && active && (visible || preferences.followsWhileClosed(.script)) }

    private func observe(_ id: UUID) {
        withObservationTracking {
            _ = (preferences.values, preferences.isNotchSeen)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.observer == id else { return }
                self.observe(id)
                self.reconcile()
            }
        }
    }

    private func cancel() {
        work?.cancel()
        work = nil
        plan = nil
        generation = UUID()
        isRunning = false
    }

    private func reconcile() {
        guard eligible, let key else { cancel(); return }
        let next = Plan(command: key, minutes: minutes)
        guard next != plan else { return }
        cancel()
        plan = next
        run(next, immediately: false)
    }

    private func run(_ plan: Plan, immediately: Bool) {
        let id = generation
        let interval = Duration.seconds(plan.minutes * 60)
        work = Task { [weak self] in
            var immediate = immediately
            while !Task.isCancelled {
                guard let self, self.isCurrent(plan, id: id) else { return }
                if !immediate, self.lastCommand == plan.command, let last = self.lastStart {
                    let due = last.advanced(by: interval)
                    if due > ContinuousClock.now {
                        do { try await Task.sleep(until: due, tolerance: interval / 20, clock: .continuous) } catch { return }
                        continue
                    }
                }
                immediate = false
                self.isRunning = true
                self.lastCommand = plan.command
                self.lastStart = ContinuousClock.now
                let result = await self.runner.run(plan.command.source)
                guard !Task.isCancelled, self.isCurrent(plan, id: id) else { return }
                self.result = result
                self.resultKey = plan.command
                self.isRunning = false
            }
        }
    }

    private func isCurrent(_ plan: Plan, id: UUID) -> Bool {
        eligible && generation == id && key == plan.command && minutes == plan.minutes
    }
}
