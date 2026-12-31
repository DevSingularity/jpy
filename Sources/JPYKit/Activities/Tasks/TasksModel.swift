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
        /// Set while these can be taken back.
        var moves: [Move] = []
    }

    struct Move: Equatable {
        var before: TaskItem
        var after: TaskItem
    }

    struct Problem: Identifiable, Equatable {
        var id: ConnectorID
        var text: String
        var canRetry: Bool
        var needsToken: Bool
    }

    private struct Completion {
        var item: TaskItem
        var order: Int
        var hasLeft = false
    }

    /// Outside changes that need more than a redraw.
    private struct Tracked: Equatable {
        var revision: Int
        var showsDone: Bool
        var showsWhileClosed: Bool
    }

    /// How long a ticked row stays, how long it can then be undone, how long a message shows, and how long Reminders gets to finish telling.
    enum Pause {
        static let leave = Duration.seconds(1.1)
        static let undo = Duration.seconds(5)
        static let note = Duration.seconds(5)
        static let sync = Duration.seconds(0.3)
    }

    static let freshness: TimeInterval = 5 * 60

    private(set) var access: RemindersAccess
    /// The system declined to show its prompt, so Settings is the only way left.
    private(set) var requestFailed = false
    /// Refreshed on the minute while visible.
    private(set) var now: Date
    private(set) var note: Note?
    /// The task whose note is shown.
    private(set) var expanded: TaskItem.ID?
    /// The next seven days and tasks without a date, in place of today. Today is the start each time.
    private(set) var looksAhead = false
    /// Kept here so closing the panel does not lose what was typed.
    var entryText = ""
    /// Half a page shows the field in place of the list.
    var isAdding = false
    /// Opens the Connections page in Settings. The app sets it.
    var openConnections: (() -> Void)?

    /// Starts a focus round with this name. Services sets it.
    var startFocus: ((String) -> Void)?

    private var lists: [ConnectorID: TaskList] = [:]
    private var failures: [ConnectorID: TaskFailure] = [:]
    private var completions: [TaskItem.ID: Completion] = [:]
    private(set) var loading: Set<ConnectorID> = []
    private var demoSources: [ConnectorID]?

    let calendar: Calendar
    @ObservationIgnored private let connections: Connections
    @ObservationIgnored private let reminders: any RemindersProvider
    @ObservationIgnored private let transport: any TaskTransport
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let pause: @Sendable (Duration) async throws -> Void

    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var tracked: Tracked?
    @ObservationIgnored private var loadedAt: [ConnectorID: Date] = [:]
    @ObservationIgnored private var loads: [ConnectorID: Task<Void, Never>] = [:]
    /// Writes to one task run in order, so an undo never overtakes the tick it reverses.
    @ObservationIgnored private var writes: [TaskItem.ID: Task<Bool, Never>] = [:]
    /// Moves on their way. Reading a list before the last one arrives would bring old dates back.
    @ObservationIgnored private var moving: [ConnectorID: Int] = [:]
    @ObservationIgnored private var timers: [TaskItem.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var noteTimer: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var storeObserver: NSObjectProtocol?
    @ObservationIgnored private var storeChange: Task<Void, Never>?
    @ObservationIgnored private var completionCount = 0
    @ObservationIgnored private let file: JSONFile<UnsentTasks>?
    @ObservationIgnored private var saved = UnsentTasks()
    @ObservationIgnored private var hasRead = false
    @ObservationIgnored private var inField: UnsentTask?
    /// Failed while another task was being typed, so they wait for the field.
    @ObservationIgnored private var waiting: [UnsentTask] = []
    @ObservationIgnored private var sending: [UnsentTask] = []
    @ObservationIgnored private var sends: [UUID: Task<Void, Never>] = [:]

    init(connections: Connections, reminders: any RemindersProvider = RemindersSource(), transport: any TaskTransport = WebTransport(),
         calendar: Calendar = .autoupdatingCurrent, clock: @escaping () -> Date = Date.init,
         pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         preferences: Preferences? = nil, folder: URL? = nil) {
        file = folder.map { JSONFile(url: $0.appending(path: "unsent-tasks.json", directoryHint: .notDirectory)) }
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

    var options: TasksOptions { preferences.values.tasksOptions }

    var compact: CompactItem? {
        let open = openItems
        guard !open.isEmpty else { return nil }
        var item = CompactItem(activity: .tasks, symbol: ActivityID.tasks.symbol, tint: ActivityID.tasks.tint, text: "\(open.count)")
        item.spoken = open.count == 1 ? "1 task left today" : "\(open.count) tasks left today"
        if options.closed == .next, let next = TaskGlance.next(in: open, at: now, calendar: calendar), let due = next.due {
            item.leading = TaskGlance.short(next.title)
            item.text = due.label(at: now, calendar: calendar)
            item.spoken = "\(next.title), \(item.text)"
        }
        return item
    }

    func escape() -> Bool {
        if isAdding { isAdding = false } else if expanded != nil { expanded = nil } else { return false }
        return true
    }

    // MARK: What the view shows

    var connected: [ConnectorID] {
        demoSources ?? (access == .granted ? [.reminders] : []) + ConnectorID.allCases.filter { $0.tasks != nil && connections.connected.contains($0) }
    }

    var phase: Phase {
        let connected = connected
        if connected.isEmpty { return .unconnected }
        let isWaiting = connected.contains { lists[$0] == nil && failures[$0] == nil }
        if isWaiting { return items.isEmpty ? .loading : .ready }
        return connected.allSatisfy { lists[$0] == nil } ? .failed : .ready
    }

    /// Today's open tasks, plus the ones just ticked that have not left yet.
    var items: [TaskItem] { items(ahead: false) }

    private func items(ahead: Bool) -> [TaskItem] {
        let open = connected.flatMap { lists[$0]?.items ?? [] }.filter { completions[$0.id] == nil }
        let ticked = completions.values.filter { !$0.hasLeft && connected.contains($0.item.source) }.map(\.item)
        return (open + ticked).filter { $0.isAhead == ahead && isShown($0) }
            .inReadingOrder(at: now, calendar: calendar, order: options.order, overdueFirst: options.overdueFirst)
    }

    /// Finished today. Empty unless asked for.
    var doneItems: [TaskItem] {
        guard options.showsDone else { return [] }
        let left = completions.values.filter(\.hasLeft).sorted { $0.order > $1.order }.map(\.item)
        // A repeating task can be done for today and open again.
        var seen = Set(items.map(\.id))
        return (left + connected.flatMap { lists[$0]?.done ?? [] }).filter { isShown($0) && seen.insert($0.id).inserted }
    }

    var groups: [TaskGroup] {
        let byList = options.grouping == .list
        if looksAhead {
            let items = items(ahead: true)
            if byList { return items.grouped(by: places) }
            return [TaskGroup(id: "dated", items: items.filter { $0.due != nil }), TaskGroup(id: "undated", title: "No date", items: items.filter { $0.due == nil })]
                .filter { !$0.items.isEmpty }
        }
        let (items, done) = (items, doneItems)
        let open = byList ? items.grouped(by: places) : [TaskGroup(id: "open", items: items)].filter { !$0.items.isEmpty }
        return open + (done.isEmpty ? [] : [TaskGroup(id: "done", title: byList ? "Done today" : nil, isDone: true, items: done)])
    }

    /// Today's, whatever the view shows.
    var openItems: [TaskItem] { items.filter { completions[$0.id] == nil } }

    var aheadCount: Int { items(ahead: true).filter { completions[$0.id] == nil }.count }
    var isReadingAhead: Bool { looksAhead && connected.contains { loading.contains($0) && lists[$0]?.includesAhead != true } }

    var places: [TaskPlace] { connected.flatMap { lists[$0]?.places ?? [] } }

    private func isShown(_ item: TaskItem) -> Bool { item.place.map { !options.hiddenPlaces.contains($0) } ?? true }

    var problems: [Problem] {
        connected.compactMap { id in
            if let failure = failures[id] {
                return Problem(id: id, text: loading.contains(id) ? "Trying \(id.title) again" : failure.text(for: id, calendar: calendar),
                               canRetry: !isPaused(id) && !loading.contains(id), needsToken: failure == .refused || failure == .missingToken)
            }
            guard let list = lists[id], looksAhead ? list.hasMoreAhead : list.hasMore else { return nil }
            return Problem(id: id, text: "\(id.title) has more than these \(list.items.filter { $0.isAhead == looksAhead }.count) tasks. The rest is only there.", canRetry: false, needsToken: false)
        }
    }

    var canUndo: Bool { !completions.isEmpty }

    func isTicked(_ item: TaskItem) -> Bool { completions[item.id] != nil }
    func isOverdue(_ item: TaskItem) -> Bool { item.due?.isOverdue(at: now, calendar: calendar) ?? false }

    // MARK: Lifecycle

    private var showsWhileClosed: Bool { isRunning && preferences.values.showsWhileClosed(.tasks) }
    private var isActive: Bool { isVisible || showsWhileClosed }

    func start() {
        isRunning = true
        readUnsent()
        if tracked == nil { track() }
        updateWork()
    }

    func stop() {
        isRunning = false
        isVisible ? setVisible(false) : updateWork()
    }

    func setVisible(_ visible: Bool) {
        guard demoSources == nil, visible != isVisible else { return }
        isVisible = visible
        if visible {
            if let note { show(note) }
        } else {
            (note, expanded, looksAhead) = (nil, nil, false)
            completions.keys.forEach(finish)
            keepUnsent()
        }
        updateWork()
    }

    func lookAhead(_ ahead: Bool) {
        (looksAhead, expanded) = (ahead, nil)
        guard demoSources == nil, ahead else { return }
        loadedAt = [:]
        loadStale()
    }

    /// Starts or ends everything that runs on its own.
    private func updateWork() {
        guard demoSources == nil else { return }
        ticker?.cancel()
        guard isActive else {
            loads.values.forEach { $0.cancel() }
            (ticker, loads, loading) = (nil, [:], [])
            if let storeObserver { NotificationCenter.default.removeObserver(storeObserver) }
            storeObserver = nil
            storeChange?.cancel()
            return
        }
        now = clock()
        readAccess()
        if storeObserver == nil { watchReminders() }
        loadStale()
        startTicker()
    }

    func requestAccess() async {
        guard demoSources == nil else { return }
        let before = access
        await reminders.requestAccess()
        readAccess()
        requestFailed = access == before && access != .granted
        load(.reminders)
    }

    var canAskForReminders: Bool { access == .notAsked && !requestFailed }

    private func readAccess() {
        access = reminders.access
        if access == .granted { requestFailed = false }
    }

    private func track() {
        let new = withObservationTracking {
            Tracked(revision: connections.revision, showsDone: options.showsDone, showsWhileClosed: preferences.values.showsWhileClosed(.tasks))
        } onChange: { [weak self] in
            Task { @MainActor in self?.track() }
        }
        guard let old = tracked, old != new else { return tracked = new }
        tracked = new
        if old.revision != new.revision { connectionsChanged() }
        if new.showsDone, !old.showsDone { loadedAt = [:] }
        updateWork()
    }

    private func connectionsChanged() {
        for id in ConnectorID.allCases where id.tasks != nil {
            loads.removeValue(forKey: id)?.cancel()
            loading.remove(id)
            (failures[id], loadedAt[id]) = (nil, nil)
            if !connections.connected.contains(id) { lists[id] = nil }
        }
    }

    private func watchReminders() {
        storeObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.remindersChanged() }
        }
    }

    /// One sync is told in many notices, so the read waits for the last of them.
    func remindersChanged() {
        storeChange?.cancel()
        storeChange = Task { [weak self, pause] in
            guard (try? await pause(Pause.sync)) != nil, !Task.isCancelled else { return }
            self?.load(.reminders)
        }
    }

    /// Visible, it follows the minute. Closed, it sleeps until what the notch says can be wrong.
    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.nextWait() else { return }
                guard (try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait > 60 ? 30 : 0.5))) != nil, let self else { return }
                self.tick()
            }
        }
    }

    func tick() {
        now = clock()
        loadStale()
    }

    private func nextWait() -> TimeInterval {
        let time = clock()
        if isVisible { return 60.05 - time.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 60) }
        return TaskGlance.nextWake(after: time, items: openItems, calendar: calendar).timeIntervalSince(time)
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
        return clock().timeIntervalSince(loaded) >= (isVisible ? Self.freshness : TaskGlance.freshness) || !calendar.isDate(loaded, inSameDayAs: clock())
    }

    private func isPaused(_ id: ConnectorID) -> Bool {
        if case .rateLimited(let until) = failures[id] { return until > clock() }
        return false
    }

    private func load(_ id: ConnectorID) {
        guard isActive, connected.contains(id), !isPaused(id), moving[id, default: 0] == 0 else { return }
        loads[id]?.cancel()
        loading.insert(id)
        let query = TaskQuery(now: clock(), calendar: calendar, includesDone: options.showsDone, includesAhead: looksAhead)
        loads[id] = Task { [weak self, clock] in
            var failure: TaskFailure?
            var list: TaskList?
            do { list = try await self?.source(id).today(query) } catch { failure = TaskFailure(error) }
            guard !Task.isCancelled, let self else { return }
            loading.remove(id)
            if let list {
                (lists[id], failures[id], loadedAt[id]) = (list, nil, clock())
                // The next due time may have changed.
                if !isVisible { startTicker() }
            } else if let failure {
                failures[id] = failure
            }
        }
    }

    /// Hidden, it only marks the list as old, so the next opening reads it again.
    private func reload(_ id: ConnectorID) {
        loadedAt[id] = nil
        load(id)
    }

    private func source(_ id: ConnectorID) throws -> any TaskSource {
        guard let connect = id.tasks else { return reminders }
        guard let token = connections.token(for: id) else { throw TaskFailure.missingToken }
        return connect(token, transport)
    }

    /// Open tasks for Search. Reminders is read on this Mac when its list is old. The others are only shown when they are already loaded.
    func knownItems() async -> [TaskItem] {
        guard demoSources == nil else { return openItems }
        now = clock()
        readAccess()
        if access == .granted, !isActive, isStale(.reminders), let list = try? await reminders.today(TaskQuery(now: now, calendar: calendar)) {
            (lists[.reminders], loadedAt[.reminders]) = (list, nil)
        }
        return openItems
    }

    // MARK: Ticking off

    func toggle(_ item: TaskItem) {
        if isTicked(item) { return undo(item.id) }
        // A repeating task can be done for today and open again ahead.
        let isOpen = lists[item.source]?.items.contains { $0.id == item.id } == true
        lists[item.source]?.done.contains { $0.id == item.id } == true && !isOpen ? reopen(item) : complete(item)
    }

    func undoLast() {
        if let last = completions.values.max(by: { $0.order < $1.order }) { undo(last.item.id) }
    }

    func toggleNote(of item: TaskItem) { expanded = expanded == item.id ? nil : item.id }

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
        lists[item.source]?.done.insert(item, at: 0)
        if item.isRepeating { sendComplete(item) }
        let write = writes[id]
        Task {
            let isDone = await write?.value == true
            if writes[id] == write { writes[id] = nil }
            if isDone { reload(item.source) }
        }
    }

    private func undo(_ id: TaskItem.ID) {
        timers.removeValue(forKey: id)?.cancel()
        guard let item = completions.removeValue(forKey: id)?.item else { return }
        restore(item)
        guard demoSources == nil, !item.isRepeating else { return }
        sendUndo(item, after: writes[id])
    }

    /// Brings back a task that was finished earlier today.
    private func reopen(_ item: TaskItem) {
        guard item.canReopen else { return }
        restore(item)
        if demoSources == nil { sendUndo(item, after: nil) }
    }

    private func sendUndo(_ item: TaskItem, after tick: Task<Bool, Never>?) {
        writes[item.id] = Task {
            // Nothing to take back when the tick itself failed.
            if let tick, await tick.value == false { return false }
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
        lists[item.source]?.done.removeAll { $0.id == item.id }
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

    var canFocus: Bool { startFocus != nil }

    func focus(on item: TaskItem) {
        startFocus?(item.title)
        show(Note(text: "Focus round started", isFailure: false))
    }

    // MARK: Another day

    /// Today, tomorrow and the rest of the week ahead, without the day it is on.
    func days(for item: TaskItem) -> [(name: String, date: Date)] {
        (0...7).compactMap { count in
            guard let day = DayStrip.shift(now, by: count, calendar: calendar), !(item.due.map { calendar.isDate($0.date, inSameDayAs: day) } ?? false) else { return nil }
            return (count == 7 ? "In a week" : count < 2 ? TaskDue.day(day).label(at: now, calendar: calendar) : day.formatted(.dateTime.weekday(.wide)), day)
        }
    }

    /// Not in a list somebody else shared to look at only.
    func canMove(_ item: TaskItem) -> Bool { item.canMove && places.first { $0.id == item.place }?.acceptsTasks != false }

    func move(_ item: TaskItem, to day: Date) { move([item], to: day) }

    /// What can be moved together: tasks from earlier days to today, and everything left to tomorrow.
    var sweeps: [(name: String, items: [TaskItem], day: Date)] {
        let open = openItems, movable = open.filter(canMove), today = calendar.startOfDay(for: now)
        let earlier = movable.filter { $0.due.map { $0.date < today } ?? false }
        guard !movable.isEmpty, let tomorrow = DayStrip.shift(now, by: 1, calendar: calendar) else { return [] }
        let all = (name: "Move \(movable.count == open.count && open.count > 1 ? "all " : "")\(movable.count) to tomorrow", items: movable, day: tomorrow)
        return (earlier.isEmpty ? [] : [(name: "Move \(earlier.count) from earlier days to today", items: earlier, day: today)]) + [all]
    }

    func move(_ items: [TaskItem], to day: Date) {
        if demoSources == nil { now = clock() }
        let moves = items.filter { canMove($0) && !isTicked($0) }.compactMap { item in
            item.due.map { due in
                var after = item
                after.due = due.moved(to: day, now: now, calendar: calendar)
                return Move(before: item, after: after)
            }
        }
        guard let day = moves.first?.after.due?.date else { return }
        let name = Self.inSentence(TaskDue.day(day).label(at: now, calendar: calendar))
        // Only said when the time it had is gone, which people would not expect.
        let timeless = moves.filter { if case .time = $0.before.due, case .day = $0.after.due { true } else { false } }.count
        let text = moves.count == 1 ? "Moved to \(name)" + (timeless > 0 ? ", at any time" : "")
            : "Moved \(moves.count) to \(name)" + (timeless > 0 ? ", \(timeless) at any time" : "")
        send(moves, says: text, canUndo: true)
    }

    func undoMove() {
        guard let moves = note?.moves, !moves.isEmpty else { return }
        send(moves.map { Move(before: $0.after, after: $0.before) }, says: "Moved back", canUndo: false)
    }

    private func send(_ moves: [Move], says text: String, canUndo: Bool) {
        note = nil
        moves.forEach { showMoved($0.after) }
        guard demoSources == nil else { return }
        // One after another for each service, which may refuse many requests at once.
        let batches = Dictionary(grouping: moves, by: \.after.source).map { source, moves in
            // A read on its way still has the old dates.
            loads.removeValue(forKey: source)?.cancel()
            loading.remove(source)
            moving[source, default: 0] += 1
            let previous = moves.map { writes[$0.after.id] }
            let batch = Task {
                var failures: [TaskItem.ID: TaskFailure] = [:], gone: TaskFailure?
                for (move, previous) in zip(moves, previous) {
                    _ = await previous?.value
                    guard let due = move.after.due else { continue }
                    // Every request to a service that is gone takes long to give up, so the first answer counts for the rest.
                    if let gone { failures[move.after.id] = gone; continue }
                    let failure = await perform(source) { try await $0.move(move.before, to: due, calendar: calendar) }
                    failures[move.after.id] = failure
                    if failure == .offline || failure == .refused { gone = failure }
                }
                return failures
            }
            let own = moves.map { move in (id: move.after.id, write: Task { await batch.value[move.after.id] == nil }) }
            own.forEach { writes[$0.id] = $0.write }
            return (source: source, moves: moves, batch: batch, own: own)
        }
        Task {
            var moved: [Move] = [], problem: String?
            for (source, moves, batch, own) in batches {
                let failures = await batch.value
                for move in moves {
                    guard let failure = failures[move.after.id] else { moved.append(move); continue }
                    showMoved(move.before)
                    problem = problem ?? failure.text(for: source, calendar: calendar)
                }
                for (id, write) in own where writes[id] == write { writes[id] = nil }
                moving[source, default: 1] -= 1
                if moving[source] == 0 { reload(source) }
            }
            if let problem {
                let failed = moves.filter { move in !moved.contains(move) }
                let what = (moves.count == 1 ? "it" : "\(failed.count) of \(moves.count)") + (canUndo ? "" : " back")
                // What did not go back can be tried again with the same button.
                show(Note(text: "Could not move \(what). \(problem)", isFailure: true,
                          moves: canUndo ? moved : failed.map { Move(before: $0.after, after: $0.before) }))
            } else {
                show(Note(text: text, isFailure: false, moves: canUndo ? moves : []))
            }
        }
    }

    /// To the list its new day belongs to.
    private func showMoved(_ item: TaskItem) {
        lists[item.source]?.items.removeAll { $0.id == item.id }
        var item = item
        item.isAhead = TaskQuery(now: now, calendar: calendar).isAhead(item.due)
        lists[item.source]?.items.append(item)
    }

    private static func inSentence(_ label: String) -> String {
        label.replacingOccurrences(of: "Tod", with: "tod").replacingOccurrences(of: "Tom", with: "tom")
    }

    // MARK: Adding

    /// Hidden lists are left out, as a task added there would vanish.
    var destinations: [TaskPlace] { places.filter { $0.acceptsTasks && !options.hiddenPlaces.contains($0.id) } }

    var destination: TaskPlace? {
        let all = destinations
        if let chosen = all.first(where: { $0.id == options.destination }) { return chosen }
        let first = all.first?.source
        return all.first { $0.source == first && $0.isDefault } ?? all.first
    }

    /// What pressing return would add.
    var draft: TaskDraft { draft(of: entryText) }

    private func draft(of text: String) -> TaskDraft {
        var draft = QuickEntry(now: now, calendar: calendar).parse(text)
        let days: Int? = switch options.defaultDue {
        case .today: 0
        case .tomorrow: 1
        case .none: nil
        }
        let due = draft.due ?? days.flatMap { DayStrip.shift(now, by: $0, calendar: calendar) }.map(TaskDue.day)
        draft.due = destination?.keepsTime == false ? due?.droppingTime(calendar) : due
        return draft
    }

    var draftDate: String { draft.due?.label(at: now, calendar: calendar) ?? "No date" }
    var canAdd: Bool { destination != nil && !draft.title.isEmpty }

    func add() {
        guard demoSources == nil, send(entryText, again: inField) else { return }
        (entryText, inField) = ("", nil)
        fillField()
        keepUnsent()
    }

    /// From Search. What is half typed in the field stays there.
    func add(_ text: String) {
        guard demoSources == nil else { return }
        if !send(text) {
            waiting.append(UnsentTask(text: text))
            fillField()
            if inField?.text != text { show(Note(text: "Saved. It comes after the task you are typing", isFailure: false)) }
        }
        keepUnsent()
    }

    private func send(_ text: String, again: UnsentTask? = nil) -> Bool {
        // Search can add while Tasks is hidden and its time stands still.
        now = clock()
        var draft = draft(of: text)
        guard !draft.title.isEmpty, let destination else { return false }
        var task = UnsentTask(text: text, place: destination.id, day: draft.due.map { Stamp.day($0.date, calendar) })
        if let again, again.isSame(as: task) { task = again }
        draft.id = task.id
        let date = (draft.due?.label(at: now, calendar: calendar)).map(Self.inSentence)
        sending.append(task)
        sends[task.id] = Task { [task, draft] in
            let failure = await perform(destination.source) { try await $0.add(draft, to: destination, calendar: calendar) }
            sending.removeAll { $0.id == task.id }
            sends[task.id] = nil
            if let failure {
                waiting.append(task)
                fillField()
                show(Note(text: failure.text(for: destination.source, calendar: calendar), isFailure: true))
            } else {
                show(Note(text: date.map { "Added for \($0)" } ?? "Added with no date", isFailure: false))
                reload(destination.source)
            }
            keepUnsent()
        }
        return true
    }

    // MARK: Not sent yet

    private func fillField() {
        guard entryText.isEmpty, !waiting.isEmpty else { return }
        let next = waiting.removeFirst()
        (entryText, inField) = (next.text, next)
    }

    private func readUnsent() {
        guard !hasRead, let file else { return }
        hasRead = true
        saved = file.load() ?? UnsentTasks()
        if entryText.isEmpty { (entryText, inField) = (saved.entry, saved.inField) }
        waiting = saved.waiting + waiting
        fillField()
    }

    private func keepUnsent() {
        // Before the first read there may be tasks on disk that are not known here.
        guard hasRead, demoSources == nil else { return }
        let now = UnsentTasks(entry: entryText, inField: inField, waiting: waiting + sending)
        guard now != saved, (try? file?.save(now)) != nil else { return }
        saved = now
    }

    /// Sends what still waits for undo and stores the rest. Returns false when nothing is on its way.
    func prepareToQuit() -> Bool {
        guard demoSources == nil else { return false }
        completions.keys.forEach(finish)
        keepUnsent()
        return !(writes.isEmpty && sends.isEmpty)
    }

    /// Ends when everything has arrived, or after the limit.
    func settle(within limit: Duration) async {
        let writes = Array(writes.values), sends = Array(sends.values)
        await withCheckedContinuation { (next: CheckedContinuation<Void, Never>) in
            var hasEnded = false
            func end() {
                if !hasEnded { hasEnded = true; next.resume() }
            }
            Task {
                for write in writes { _ = await write.value }
                for send in sends { await send.value }
                end()
            }
            Task {
                try? await Task.sleep(for: limit)
                end()
            }
        }
    }
}

// MARK: Demo

extension TasksModel {
    func loadDemo() {
        access = .granted
        let day = calendar.date(from: DateComponents(year: 2026, month: 3, day: 11)) ?? now
        now = calendar.date(bySettingHour: 10, minute: 12, second: 0, of: day) ?? day
        lists = TasksDemo.lists(on: day, calendar: calendar)
        demoSources = ConnectorID.allCases.filter { lists[$0] != nil }
    }

    /// One service with more tasks than it hands out at once, and long names.
    func showDemoTickTick() {
        let place = TaskPlace(source: .ticktick, key: "inbox", title: "Eingang", isDefault: true)
        let titles = ["Steuererklärung für das vergangene Jahr abgeben", "Geburtstagsgeschenk für Großmutter besorgen", "Zahnarzttermin bestätigen", "Paket abholen"]
        let items = titles.enumerated().map { index, title in
            TaskItem(source: .ticktick, key: title, title: title, due: index == 0 ? .day(now.addingTimeInterval(-86_400)) : .time(now.addingTimeInterval(Double(index) * 5400)),
                     priority: index == 0 ? .high : .none, place: place.id)
        }
        (lists, demoSources) = ([.ticktick: TaskList(items: items, places: [place], hasMore: true)], [.ticktick])
    }
}
