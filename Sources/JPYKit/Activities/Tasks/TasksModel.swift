import EventKit
import Foundation
import Observation

@MainActor @Observable
final class TasksModel: ActivityModel {
    let preferences: Preferences
    enum Phase: Equatable { case unconnected, loading, failed, ready }

    struct Note: Equatable {
        var text: String
        var isFailure: Bool
    }

    struct Problem: Identifiable, Equatable {
        var id: ConnectorID
        var text: String
        var canRetry: Bool
    }

    private struct Completion {
        var item: TaskItem
        var order: Int
        var hasLeft = false
    }

    /// How long a ticked row stays, how long it can then be undone, and how long a message shows.
    enum Pause {
        static let leave = Duration.seconds(1.1)
        static let undo = Duration.seconds(5)
        static let note = Duration.seconds(5)
    }

    static let freshness: TimeInterval = 5 * 60

    private(set) var access: RemindersAccess
    /// The system declined to show its prompt, so Settings is the only way left.
    private(set) var requestFailed = false
    /// Refreshed on the minute while visible.
    private(set) var now: Date
    private(set) var note: Note?
    /// Kept here so closing the panel does not lose what was typed.
    var entryText = ""
    var destinationID: String?

    private var lists: [ConnectorID: TaskList] = [:]
    private var failures: [ConnectorID: TaskFailure] = [:]
    private var completions: [TaskItem.ID: Completion] = [:]
    private var demoSources: [ConnectorID]?

    let calendar: Calendar
    @ObservationIgnored private let connections: Connections
    @ObservationIgnored private let reminders: any RemindersProvider
    @ObservationIgnored private let transport: any TaskTransport
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let pause: @Sendable (Duration) async throws -> Void

    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isTracking = false
    @ObservationIgnored private var loadedAt: [ConnectorID: Date] = [:]
    @ObservationIgnored private var loads: [ConnectorID: Task<Void, Never>] = [:]
    /// Writes to one task run in order, so an undo never overtakes the tick it reverses.
    @ObservationIgnored private var writes: [TaskItem.ID: Task<Bool, Never>] = [:]
    @ObservationIgnored private var timers: [TaskItem.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var noteTimer: Task<Void, Never>?
    @ObservationIgnored private var minute: Task<Void, Never>?
    @ObservationIgnored private var storeObserver: NSObjectProtocol?
    @ObservationIgnored private var completionCount = 0

    init(connections: Connections, reminders: any RemindersProvider = RemindersSource(), transport: any TaskTransport = WebTransport(),
         calendar: Calendar = .autoupdatingCurrent, clock: @escaping () -> Date = Date.init,
         pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.connections = connections
        self.reminders = reminders
        self.transport = transport
        self.calendar = calendar
        self.clock = clock
        self.pause = pause
        access = .notAsked
        now = clock()
    }

    var compact: CompactItem? { nil }

    // MARK: What the view shows

    var connected: [ConnectorID] {
        demoSources ?? (access == .granted ? [.reminders] : []) + [.todoist, .linear].filter(connections.connected.contains)
    }

    var phase: Phase {
        let connected = connected
        if connected.isEmpty { return .unconnected }
        let isWaiting = connected.contains { lists[$0] == nil && failures[$0] == nil }
        if isWaiting { return items.isEmpty ? .loading : .ready }
        return connected.allSatisfy { lists[$0] == nil } ? .failed : .ready
    }

    /// Open tasks, plus the ones just ticked that have not left yet.
    var items: [TaskItem] {
        let open = connected.flatMap { lists[$0]?.items ?? [] }.filter { completions[$0.id] == nil }
        return (open + completions.values.filter { !$0.hasLeft && connected.contains($0.item.source) }.map(\.item)).inReadingOrder(at: now, calendar: calendar)
    }

    var openItems: [TaskItem] { items.filter { !isDone($0) } }

    var problems: [Problem] {
        connected.compactMap { id in
            failures[id].map { Problem(id: id, text: $0.text(for: id, calendar: calendar), canRetry: !isPaused(id)) }
        }
    }

    var canUndo: Bool { !completions.isEmpty }

    func isDone(_ item: TaskItem) -> Bool { completions[item.id] != nil }
    func isOverdue(_ item: TaskItem) -> Bool { item.due?.isOverdue(at: now, calendar: calendar) ?? false }

    // MARK: Lifecycle

    func start() {
        isRunning = true
        if !isTracking { trackConnections() }
    }

    func stop() {
        isRunning = false
        setVisible(false)
    }

    func setVisible(_ visible: Bool) {
        guard demoSources == nil, visible != isVisible else { return }
        isVisible = visible
        if visible {
            now = clock()
            access = reminders.access
            if access == .granted { requestFailed = false }
            if let note { show(note) }
            watchReminders()
            minute = Task { [weak self] in await self?.tickEveryMinute() }
            loadStale()
        } else {
            minute?.cancel()
            loads.values.forEach { $0.cancel() }
            loads = [:]
            if let storeObserver { NotificationCenter.default.removeObserver(storeObserver) }
            storeObserver = nil
            note = nil
            completions.keys.forEach(finish)
        }
    }

    func requestAccess() async {
        guard demoSources == nil else { return }
        let before = access
        await reminders.requestAccess()
        access = reminders.access
        requestFailed = access == before && access != .granted
        load(.reminders)
    }

    private func trackConnections() {
        isTracking = true
        withObservationTracking { _ = connections.revision } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.isTracking = false
                self.connectionsChanged()
                if self.isRunning { self.trackConnections() }
            }
        }
    }

    private func connectionsChanged() {
        for id in [ConnectorID.todoist, .linear] {
            loads.removeValue(forKey: id)?.cancel()
            (failures[id], loadedAt[id]) = (nil, nil)
            if !connections.connected.contains(id) { lists[id] = nil }
        }
        loadStale()
    }

    private func watchReminders() {
        storeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.load(.reminders) }
        }
    }

    private func tickEveryMinute() async {
        while !Task.isCancelled {
            let past = clock().timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60)
            guard (try? await Task.sleep(for: .seconds(60 - past + 0.05), tolerance: .milliseconds(500))) != nil else { return }
            now = clock()
        }
    }

    // MARK: Loading

    func retry(_ id: ConnectorID) {
        note = nil
        load(id)
    }

    private func loadStale() {
        connected.filter(isStale).forEach(load)
    }

    private func isStale(_ id: ConnectorID) -> Bool {
        guard let loaded = loadedAt[id] else { return true }
        return clock().timeIntervalSince(loaded) >= Self.freshness || !calendar.isDate(loaded, inSameDayAs: clock())
    }

    private func isPaused(_ id: ConnectorID) -> Bool {
        if case .rateLimited(let until) = failures[id] { return until > clock() }
        return false
    }

    private func load(_ id: ConnectorID) {
        guard isVisible, connected.contains(id), !isPaused(id) else { return }
        loads[id]?.cancel()
        loads[id] = Task { [weak self, calendar, clock] in
            do {
                guard let source = try self?.source(id) else { return }
                let list = try await source.today(now: clock(), calendar: calendar)
                guard !Task.isCancelled, let self else { return }
                self.lists[id] = list
                self.failures[id] = nil
                self.loadedAt[id] = clock()
            } catch {
                guard !Task.isCancelled, let failure = TaskFailure(error) else { return }
                self?.failures[id] = failure
            }
        }
    }

    /// Hidden, it only marks the list as old, so the next opening reads it again.
    private func reload(_ id: ConnectorID) {
        loadedAt[id] = nil
        load(id)
    }

    private func source(_ id: ConnectorID) throws -> any TaskSource {
        if id == .reminders { return reminders }
        guard let token = connections.token(for: id) else { throw TaskFailure.missingToken }
        return id == .linear ? LinearSource(token: token, transport: transport) : TodoistSource(token: token, transport: transport)
    }

    // MARK: Ticking off

    func toggle(_ item: TaskItem) {
        isDone(item) ? undo(item.id) : complete(item)
    }

    func undoLast() {
        if let last = completions.values.max(by: { $0.order < $1.order }) { undo(last.item.id) }
    }

    /// Repeating tasks move to their next date when completed, which cannot be undone, so those wait until undo is over.
    private func complete(_ item: TaskItem) {
        completionCount += 1
        note = nil
        completions[item.id] = Completion(item: item, order: completionCount)
        guard demoSources == nil else { return }
        if !item.isRepeating { sendComplete(item) }
        timers[item.id] = Task { [weak self, pause] in
            guard (try? await pause(Pause.leave)) != nil, !Task.isCancelled else { return }
            self?.completions[item.id]?.hasLeft = true
            guard (try? await pause(Pause.undo)) != nil, !Task.isCancelled else { return }
            self?.finish(item.id)
        }
    }

    private func finish(_ id: TaskItem.ID) {
        timers.removeValue(forKey: id)?.cancel()
        guard let item = completions.removeValue(forKey: id)?.item else { return }
        lists[item.source]?.items.removeAll { $0.id == id }
        if item.isRepeating { sendComplete(item) }
        let write = writes.removeValue(forKey: id)
        Task {
            if await write?.value == true { reload(item.source) }
        }
    }

    private func undo(_ id: TaskItem.ID) {
        timers.removeValue(forKey: id)?.cancel()
        guard let item = completions.removeValue(forKey: id)?.item else { return }
        restore(item)
        guard demoSources == nil, !item.isRepeating else { return }
        let tick = writes[id]
        writes[id] = Task {
            // Nothing to take back when the tick itself failed.
            guard await tick?.value == true else { return false }
            let failure = await perform(item.source) { try await $0.undoComplete(item) }
            if let failure { show(Note(text: "Could not undo. \(failure.text(for: item.source, calendar: calendar))", isFailure: true)) }
            reload(item.source)
            return failure == nil
        }
    }

    private func sendComplete(_ item: TaskItem) {
        let previous = writes[item.id]
        writes[item.id] = Task {
            _ = await previous?.value
            guard let failure = await perform(item.source, { try await $0.complete(item) }) else { return true }
            timers.removeValue(forKey: item.id)?.cancel()
            let wasUndone = completions.removeValue(forKey: item.id) == nil && lists[item.source]?.items.contains { $0.id == item.id } == true
            if !wasUndone {
                restore(item)
                show(Note(text: failure.text(for: item.source, calendar: calendar), isFailure: true))
            }
            return false
        }
    }

    private func restore(_ item: TaskItem) {
        guard lists[item.source]?.items.contains(where: { $0.id == item.id }) == false else { return }
        lists[item.source]?.items.append(item)
    }

    /// Runs to the end even when the panel closes. A pause the service asked for also stops reads.
    private func perform(_ id: ConnectorID, _ work: (any TaskSource) async throws -> Void) async -> TaskFailure? {
        if isPaused(id) { return failures[id] }
        do {
            try await work(source(id))
            return nil
        } catch {
            let failure = TaskFailure(error) ?? .unreadable
            if case .rateLimited = failure { failures[id] = failure }
            return failure
        }
    }

    /// A message that arrives while hidden waits for the next opening.
    private func show(_ note: Note) {
        noteTimer?.cancel()
        self.note = note
        guard isVisible else { return }
        noteTimer = Task { [weak self, pause] in
            guard (try? await pause(Pause.note)) != nil, !Task.isCancelled else { return }
            self?.note = nil
        }
    }

    // MARK: Adding

    var destinations: [TaskDestination] { connected.flatMap { lists[$0]?.destinations ?? [] } }
    var destination: TaskDestination? { destinations.first { $0.id == destinationID } ?? destinations.first }

    /// What pressing return would add. No typed date means today, as this is today's list.
    var draft: TaskDraft {
        var draft = QuickEntry(now: now, calendar: calendar).parse(entryText)
        let due = draft.due ?? .day(calendar.startOfDay(for: now))
        draft.due = destination?.keepsTime == false ? due.droppingTime(calendar) : due
        return draft
    }

    var draftDate: String { draft.due?.label(at: now, calendar: calendar) ?? "" }
    var canAdd: Bool { destination != nil && !draft.title.isEmpty }

    func add() {
        guard demoSources == nil, canAdd, let destination else { return }
        let (draft, text) = (draft, entryText)
        let date = draftDate.replacingOccurrences(of: "Tod", with: "tod").replacingOccurrences(of: "Tom", with: "tom")
        entryText = ""
        Task {
            let failure = await perform(destination.source) { try await $0.add(draft, to: destination, calendar: calendar) }
            if let failure {
                if entryText.isEmpty { entryText = text }
                show(Note(text: failure.text(for: destination.source, calendar: calendar), isFailure: true))
            } else {
                show(Note(text: "Added for \(date)", isFailure: false))
                reload(destination.source)
            }
        }
    }
}

// MARK: Demo

extension TasksModel {
    func loadDemo() {
        demoSources = [.reminders, .todoist, .linear]
        access = .granted
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11)) ?? now
        func on(_ days: Int) -> Date { DayStrip.shift(day, by: days, calendar: calendar) ?? day }
        func at(_ hour: Int, _ minute: Int = 0) -> TaskDue {
            .time(calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day)
        }
        func task(_ source: ConnectorID, _ title: String, _ due: TaskDue?, _ priority: TaskPriority = .none, code: String? = nil) -> TaskItem {
            TaskItem(source: source, key: title, title: title, due: due, priority: priority, code: code)
        }
        now = calendar.date(bySettingHour: 10, minute: 12, second: 0, of: day) ?? day
        lists = [
            .reminders: TaskList(items: [task(.reminders, "Renew passport", .day(on(-2)), .high), task(.reminders, "Pick up parcel", at(17, 30)),
                                         task(.reminders, "Water the plants", .day(day))], destinations: [.init(source: .reminders)]),
            .todoist: TaskList(items: [task(.todoist, "Send invoice to Northwind", at(14), .high), task(.todoist, "Book train to Lyon", .day(day))],
                               destinations: [.init(source: .todoist)]),
            .linear: TaskList(items: [task(.linear, "Fix sync after wake", .day(on(-1)), .urgent, code: "ENG-214"),
                                      task(.linear, "Write migration notes", .day(day), .medium, code: "ENG-198")],
                              destinations: [.init(source: .linear, team: .init(id: "team", name: "Engineering", assignee: "me"))]),
        ]
    }
}
