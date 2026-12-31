import Foundation
import Observation
import SwiftUI

@MainActor @Observable
final class ScriptModel: ActivityModel {
    /// What a tile can show: the progress of other programs, or one command.
    enum Pane: Identifiable, Equatable {
        case progress, command(ScriptCommand)

        var command: ScriptCommand? { if case .command(let command) = self { command } else { nil } }
        var id: UUID? { command?.id }
        var title: String { command?.title ?? "Progress" }
    }

    private struct Plan: Equatable {
        var id: UUID
        var source: String
        var minutes: Int
    }

    static let widest = 4
    private static let legacyID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    let progress: ProgressFolder
    private let preferences: Preferences
    private let runner: ScriptRunner
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored private var watch: ChoiceWatch<[Plan]>?
    @ObservationIgnored private var progressWatch: ChoiceWatch<Bool>?
    private var isDemo = false
    private var samples = ScriptModel.samples
    private var runs: [UUID: ScriptRun] = [:]
    private var visible = false
    private var active = false
    /// How many whole pages and windows show it.
    private var wideViews = 0
    /// Somebody went on from the progress of other programs to the commands. Something new brings it back.
    private var passedProgress: Set<ProgramProgress.ID>?

    convenience init(preferences: Preferences) {
        self.init(preferences: preferences, runner: ScriptRunner())
    }

    init(preferences: Preferences, runner: ScriptRunner, progress: ProgressFolder? = nil) {
        (self.preferences, self.runner, self.progress) = (preferences, runner, progress ?? ProgressFolder())
    }

    // MARK: Commands

    var options: ScriptOptions { preferences.values.scriptOptions }

    var commands: [ScriptCommand] {
        if let commands = options.commands { return commands }
        let source = preferences.values.scriptCommand
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return isDemo ? samples.map(\.command) : [] }
        return [ScriptCommand(id: Self.legacyID, name: "Command", command: source)]
    }

    var selection: ScriptCommand? {
        commands.first { $0.id == options.selectedID } ?? commands.first
    }

    /// For commands without an interval of their own.
    var minutes: Int { min(max(options.minutes ?? preferences.values.scriptMinutes, 1), 1_440) }

    func minutes(of command: ScriptCommand) -> Int { command.minutes.map { min(max($0, 1), 1_440) } ?? minutes }

    var output: ScriptOutput? { selection.flatMap(output) }
    var isRunning: Bool { selection.map(isRunning) ?? false }

    func output(of command: ScriptCommand) -> ScriptOutput? {
        isDemo ? samples.first { $0.command.id == command.id }?.output ?? .demo : run(of: command)?.output
    }

    func isRunning(_ command: ScriptCommand) -> Bool { run(of: command)?.isRunning ?? false }

    /// What an earlier version of the same command printed does not count.
    private func run(of command: ScriptCommand) -> ScriptRun? {
        runs[command.id].flatMap { $0.source == command.command ? $0 : nil }
    }

    func tint(for output: ScriptOutput) -> Color {
        if options.colorsByExitStatus, !output.status.succeeded { return Theme.red }
        if let dye = output.card?.dye { return Color(ScriptDye(hex: dye, otherwise: ActivityID.script.tint)) }
        return output.card?.needsYou == true ? Theme.orange : ActivityID.script.tint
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

    func reorder(_ commands: [ScriptCommand]) { preferences.values.scriptOptions.commands = commands }

    // MARK: Side by side

    /// The first ones, and always the chosen one.
    private func firstCommands(_ limit: Int) -> [ScriptCommand] {
        let first = Array(commands.prefix(limit))
        guard let selection, !first.contains(where: { $0.id == selection.id }) else { return first }
        return first.dropLast() + [selection]
    }

    private var hasProgress: Bool { !progress.entries.isEmpty }

    func panes(_ size: ActivitySize) -> [Pane] {
        if size == .full { return (hasProgress ? [.progress] : []) + firstCommands(Self.widest - (hasProgress ? 1 : 0)).map(Pane.command) }
        let ids = progress.entries.map(\.id)
        if hasProgress, commands.isEmpty || passedProgress.map({ !$0.isSuperset(of: ids) }) ?? true { return [.progress] }
        return selection.map { [.command($0)] } ?? []
    }

    /// What comes after the one a half tile shows. nil when there is nothing else.
    var nextPane: Pane? {
        let all = (hasProgress ? [Pane.progress] : []) + commands.map(Pane.command)
        guard all.count > 1, let shown = panes(.half).first, let index = all.firstIndex(where: { $0.id == shown.id }) else { return nil }
        return all[(index + 1) % all.count]
    }

    func showNext() {
        guard let nextPane else { return }
        passedProgress = nextPane == .progress ? nil : Set(progress.entries.map(\.id))
        if let id = nextPane.id { preferences.values.scriptOptions.selectedID = id }
    }

    // MARK: Closed

    var compact: CompactItem? {
        guard isDemo || preferences.values.showsWhileClosed(.script) else { return nil }
        if let entry = progress.entries.first(where: { $0.state == .running && $0.card.needsYou }) { return item(for: entry) }
        let cards = ([selection].compactMap { $0 } + firstCommands(Self.widest)).lazy.compactMap { command in self.output(of: command).map { (command, $0) } }
        if let (command, output) = cards.first(where: { $0.1.card?.needsYou == true }) { return item(for: command, output) }
        if let entry = progress.justOver ?? progress.entries.first(where: { $0.state == .running }) { return item(for: entry) }
        guard let selection, let output else { return nil }
        return item(for: selection, output)
    }

    private func item(for command: ScriptCommand, _ output: ScriptOutput) -> CompactItem {
        let card = output.shown, title = card.title ?? command.title, needsYou = output.card?.needsYou == true
        let line = needsYou || options.closed == .output ? card.closed ?? card.value ?? (needsYou ? "Needs you" : nil) : nil
        let gauge = line == nil ? nil : card.gauge, symbol = line == nil ? nil : card.symbol
        return CompactItem(activity: .script, symbol: symbol ?? ActivityID.script.symbol, tint: tint(for: output),
                           text: line.map { card.closed ?? short($0) } ?? output.status.compactTitle,
                           progress: gauge, leading: gauge == nil && symbol == nil ? short(title) : nil,
                           needsAttention: needsYou, spoken: "\(title), \(line ?? output.status.title)\(needsYou ? ", needs you" : "")")
    }

    private func item(for entry: ProgramProgress) -> CompactItem {
        let title = NextEvent.short(entry.title), isRunning = entry.state == .running, needsYou = isRunning && entry.card.needsYou
        let text = isRunning ? entry.card.closed ?? entry.percent ?? (needsYou ? "Needs you" : nil) : nil
        return CompactItem(activity: .script, symbol: entry.symbol, tint: entry.tint, text: text ?? title, progress: isRunning ? entry.progress : nil,
                           leading: text == nil ? nil : title, needsAttention: needsYou, isUnderWay: true,
                           spoken: [entry.title, text ?? entry.word, needsYou ? "needs you" : nil].compactMap { $0 }.joined(separator: ", "))
    }

    private func short(_ text: String) -> String {
        text.count > 8 ? String(text.prefix(7)) + "…" : text
    }

    // MARK: Running

    func start() {
        guard !isDemo, !active else { return }
        active = true
        watch = ChoiceWatch { [weak self] in self?.plans ?? [] } onChange: { [weak self] _ in self?.reconcile() }
        progressWatch = ChoiceWatch { [weak self] in self?.followsProgress ?? false } onChange: { [weak self] _ in self?.reconcile() }
    }

    func stop() {
        (active, visible, watch, progressWatch) = (false, false, nil, nil)
        reconcile()
    }

    func setVisible(_ visible: Bool) {
        if visible, !active { start() }
        self.visible = visible
        reconcile()
    }

    func appeared(_ size: ActivitySize) { if size == .full { wideViews += 1; reconcile() } }
    func disappeared(_ size: ActivitySize) { if size == .full { wideViews -= 1; reconcile() } }

    func runAgain() { selection.map(runAgain) }

    func runAgain(_ command: ScriptCommand) {
        guard active, visible else { return }
        run(of: command)?.runAgain()
    }

    /// Only what somebody can see. While closed that is the chosen command, and those that could need you.
    private var plans: [Plan] {
        guard !isDemo, active else { return [] }
        var wanted = visible ? panes(wideViews > 0 ? .full : .half).compactMap(\.command) : []
        if preferences.followsWhileClosed(.script) { wanted += [selection].compactMap { $0 } + firstCommands(Self.widest).filter(mayNeedYou) }
        return wanted.reduce(into: []) { plans, command in
            guard !plans.contains(where: { $0.id == command.id }), !command.command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            plans.append(Plan(id: command.id, source: command.command, minutes: minutes(of: command)))
        }
    }

    /// Plain text never does, so one look is enough. After a failure the card may come back.
    func mayNeedYou(_ command: ScriptCommand) -> Bool {
        run(of: command)?.output.map { $0.card != nil && !$0.isMenu || !$0.status.succeeded } ?? true
    }

    private var followsProgress: Bool { !isDemo && active && options.showsProgress && (visible || preferences.followsWhileClosed(.script)) }

    private func reconcile() {
        guard !isDemo else { return }
        let plans = plans
        for (id, run) in runs where !plans.contains(where: { $0.id == id && $0.source == run.source }) {
            run.stop()
            if !commands.contains(where: { $0.id == id && $0.command == run.source }) { runs[id] = nil }
        }
        for plan in plans {
            if runs[plan.id] == nil { runs[plan.id] = ScriptRun(source: plan.source, runner: runner) }
            runs[plan.id]?.follow(every: plan.minutes)
        }
        followsProgress ? progress.follow() : progress.rest()
        // Also after a reset, and when another setup comes.
        if !options.showsProgress, progress.isOpen { progress.close() }
    }

    /// False when jpy could not make the folder.
    func setShowsProgress(_ shows: Bool) -> Bool {
        if !isDemo {
            if !shows { progress.close() } else if !progress.open() { return false }
        }
        preferences.values.scriptOptions.showsProgress = shows
        return true
    }

    // MARK: Samples

    func loadDemo() {
        stop()
        isDemo = true
    }

    /// Long words, plain text, a failure and a card that needs you.
    func showOddSamples() { samples = Self.oddSamples }

    /// What a script for xbar or SwiftBar prints.
    func showMenuSamples() { samples = Self.menuSamples }

    static let samples: [(command: ScriptCommand, output: ScriptOutput)] = [
        (ScriptCommand(id: legacyID, name: "Disk space", command: ""), .demo),
        sample(2, "Git status", #"{"card":1,"title":"main","closed":"3","value":"3 changes","rows":[{"label":"README.md","value":"M"},{"label":"docs/guide.md","value":"M"},{"label":"notes.txt","value":"??"}]}"#),
        sample(3, "Visitors", #"{"card":1,"value":"1,204","chart":[640,710,820,790,960,1010,1204],"rows":[{"label":"Yesterday","value":"1,010","link":"https://example.com/report"}]}"#),
        sample(4, "Battery health", #"{"card":1,"value":"92%","gauge":0.92,"rows":[{"label":"Cycles","value":"148"},{"label":"Condition","value":"Normal"}]}"#),
    ]

    private static let oddSamples: [(command: ScriptCommand, output: ScriptOutput)] = [
        sample(1, "Speicherplatz auf der Zeitmaschine", "Letzte Sicherung vor 3 Tagen\nMacintosh HD | 1.234,56 GB verfügbar\nSicherungsvolume im Arbeitszimmer | 98 %", .timedOut),
        sample(2, "Nightly", #"{"card":1,"closed":"3 failed","symbol":"hammer.fill","title":"Veröffentlichungsprüfung","value":"3 von 1.418 fehlgeschlagen","attention":true,"link":"https://example.com/a","rows":[{"label":"Benachrichtigungseinstellungen","value":"rot","link":"https://example.com/b"},{"label":"Kalender","link":"https://example.com/c"}]}"#),
        sample(3, "Temperature", #"{"card":1,"value":"-3.5°","chart":[4,2.5,0,-1,-3,-3.5]}"#),
        sample(4, "Quiet", "", .exited(3)),
    ]

    private static let menuSamples: [(command: ScriptCommand, output: ScriptOutput)] = [
        sample(1, "Builds", """
            2 failed | color=red sfimage=hammer.fill
            ---
            main | 4 min | color=green sfimage=checkmark.circle.fill href=https://example.com/main
            release | failed | color=red sfimage=xmark.circle.fill href=https://example.com/release
            Benachrichtigungseinstellungen überarbeiten und prüfen | length=34 href=https://example.com/a
            ---
            Refresh | refresh=true
            Restart the runner | bash=/usr/local/bin/restart terminal=false
            """),
        sample(2, "Shop", "€1,204 | color=#1a7f37\n---\nOrders\n--Waiting to be sent | color=#8B0000\n--Returned | color=gray\nOpen the shop | href=https://example.com/shop"),
        sample(3, "Weather", "68% rain | color=blue\n---\nForecast | 12 km/h | href=https://example.com\n---\nRestart the station | bash=/bin/restart\nRefresh | refresh=true"),
    ]

    private static func sample(_ number: UInt8, _ name: String, _ text: String, _ status: ScriptOutput.Status = .exited(0)) -> (command: ScriptCommand, output: ScriptOutput) {
        (ScriptCommand(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, number)), name: name, command: ""), ScriptOutput(text: text, status: status))
    }
}
