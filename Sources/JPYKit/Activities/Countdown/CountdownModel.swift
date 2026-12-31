import AppKit
import Observation

@MainActor @Observable
final class CountdownModel: ActivityModel {
    struct Deleted: Equatable {
        var item: CountdownItem
        var index: Int
        var date: Date
    }

    let preferences: Preferences
    private(set) var items: [CountdownItem] = []
    private(set) var now: Date
    private(set) var zone: TimeZone
    /// Set when the file is there but cannot be read. Nothing is written over it.
    private(set) var loadError: String?
    private(set) var saveError: String?
    /// Oldest first, so undo goes back one at a time.
    private var gone: [Deleted] = []
    var deleted: Deleted? { gone.last }
    /// The form on the tile. nil shows the dates.
    var draft: CountdownDraft?
    /// What came of "Count down to this" in Calendar.
    private(set) var answer: Answer?
    /// Set from the tile for this visit only.
    var pageForNow: CountdownOptions.Page?

    /// Something is tomorrow or today.
    @ObservationIgnored var warn: (HUDEvent) -> Void = { _ in }
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var morning: Task<Void, Never>?
    static let saidKey = "countdown.said"

    @ObservationIgnored private let store: CountdownStore
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let currentZone: () -> TimeZone
    @ObservationIgnored private let center: NotificationCenter
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var minuteTask: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private var saidDay: Int?
    private var isDemo = false

    convenience init(preferences: Preferences? = nil) {
        self.init(preferences: preferences, store: CountdownStore(), defaults: .standard)
    }

    init(
        preferences: Preferences? = nil,
        store: CountdownStore,
        now: @escaping () -> Date = Date.init,
        zone: @escaping () -> TimeZone = { .current },
        center: NotificationCenter = .default,
        defaults: UserDefaults? = nil
    ) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.store = store
        self.center = center
        self.defaults = defaults
        clock = now
        currentZone = zone
        self.now = now()
        self.zone = zone()
    }

    // MARK: Reading

    var options: CountdownOptions {
        get { preferences.values.countdownOptions }
        set { preferences.values.countdownOptions = newValue }
    }

    var page: CountdownOptions.Page { pageForNow ?? options.page }
    var today: WallDay { WallDay(now, in: zone) }
    var locale: Locale { isDemo ? Locale(identifier: "en_US") : .current }
    var shown: [CountdownItem] { CountdownItem.arranged(items, today: today, options: options) }

    private var calendar: Calendar {
        var calendar = isDemo ? Calendar(identifier: .gregorian) : .current
        calendar.timeZone = zone
        return calendar
    }

    /// Friday and Saturday in some countries.
    private var weekend: Set<Int> {
        let calendar = calendar
        return Set((0..<7).map { today.adding($0) }.filter { calendar.isDateInWeekend($0.start(in: zone)) }.map(\.weekday))
    }

    func count(_ item: CountdownItem) -> CountdownCount {
        CountdownCount(item, today: today, style: options.style, hours: options.hoursOnLastDay ? hoursLeft(to: item) : nil, weekend: weekend)
    }

    private func hoursLeft(to item: CountdownItem) -> Int {
        max(1, Int((item.target(today: today).start(in: zone).timeIntervalSince(now) / 3600).rounded(.up)))
    }

    /// "Sun, Mar 14", and how many years when that is known.
    func detail(_ item: CountdownItem) -> String {
        let target = item.target(today: today).text(today: today, locale: locale)
        if case .since = item.status(today: today) { return "Since \(target)" }
        guard let years = item.years(today: today) else { return target }
        return "\(target), \(years) \(years == 1 ? "year" : "years")"
    }

    func progress(_ item: CountdownItem) -> Double? { item.progress(today: today) }
    func passed(_ unit: TimePassed.Unit) -> TimePassed { TimePassed(unit, at: now, calendar: calendar) }
    var dateLine: String { today.text(today: today, locale: locale) }

    var compact: CompactItem? {
        switch options.closed {
        case .month: return passedItem(.month)
        case .year: return passedItem(.year)
        case .next: return shown.first.map(compactItem)
        case .item(let id): return (items.first { $0.id == id } ?? shown.first).map(compactItem)
        }
    }

    private func compactItem(_ item: CountdownItem) -> CompactItem {
        let isEmoji = CountdownIcon.isEmoji(item.icon)
        return CompactItem(activity: .countdown, symbol: isEmoji ? ActivityID.countdown.symbol : item.icon, tint: item.tint.color,
                           text: count(item).short, leading: isEmoji ? item.icon : nil, spoken: "\(item.title), \(count(item).text)")
    }

    private func passedItem(_ unit: TimePassed.Unit) -> CompactItem {
        let passed = passed(unit)
        return CompactItem(activity: .countdown, symbol: ActivityID.countdown.symbol, tint: ActivityID.countdown.tint,
                           text: passed.percent, progress: passed.fraction, spoken: "\(passed.percent) of the \(unit == .month ? "month" : "year") has passed")
    }

    // MARK: Changing

    /// One step back: out of the form, then out of a page opened for this visit. False when there is nothing to leave.
    func escape() -> Bool {
        guard isVisible, answer != nil || draft != nil || pageForNow != nil else { return false }
        if answer != nil { answer = nil } else if draft != nil { draft = nil } else { pageForNow = nil }
        return true
    }

    func newDraft() { draft = CountdownDraft() }
    func edit(_ item: CountdownItem) { draft = CountdownDraft(editing: item) }

    /// Returns false when a name or a date is still missing.
    @discardableResult
    func commit(_ draft: CountdownDraft) -> Bool {
        // Settings can be the first to touch the list. Saving without loading would lose what was there.
        load()
        guard loadError == nil, let item = draft.item(today: today, locale: locale) else { return false }
        if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item } else { items.append(item) }
        save()
        return true
    }

    func commitDraft() {
        if let draft, commit(draft) { self.draft = nil }
    }

    /// Adds an event with the date it has now. A half typed date waits behind the answer.
    func add(_ wish: CountdownWish) {
        load()
        if !isDemo { refresh() }
        guard loadError == nil else { return }
        let title = UntrustedText.line(wish.title, limit: 80) ?? "Event"
        let plain = CountdownItem(title: title, day: wish.day, added: today, icon: CountdownIcon.suggested(for: title) ?? CountdownIcon.standard)
        // Takes an emoji out of the name, as typing it does.
        let item = CountdownDraft(editing: plain).item(today: today, locale: locale) ?? plain
        let known = items.first { $0.title == item.title && $0.target(today: today) == item.day && !$0.countsUp }
        if known == nil {
            items.append(item)
            save()
        }
        answer = Answer(item: known ?? item, wish: wish, isNew: known == nil)
    }

    func closeAnswer() { answer = nil }

    func undoAnswer() {
        if let answer, answer.isNew { items.removeAll { $0.id == answer.item.id } }
        answer = nil
        save()
    }

    func update(_ item: CountdownItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }), items[index] != item else { return }
        items[index] = item
        save()
    }

    func delete(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        gone.append(Deleted(item: items.remove(at: index), index: index, date: clock()))
        if draft?.original?.id == id { draft = nil }
        save()
    }

    func undoDelete() {
        guard let deleted = gone.popLast() else { return }
        items.insert(deleted.item, at: min(deleted.index, items.count))
        save()
    }

    /// Moves past the neighbour people can see, and keeps the order they see from then on.
    func move(_ id: UUID, by offset: Int) {
        var visible = shown
        guard let index = visible.firstIndex(where: { $0.id == id }), visible.indices.contains(index + offset) else { return }
        visible.swapAt(index, index + offset)
        let hidden = items.filter { item in !visible.contains { $0.id == item.id } }
        items = visible + hidden
        if options.sort != .hand { options.sort = .hand }
        save()
    }

    func retry() {
        hasLoaded = false
        load()
    }

    func showInFinder() { NSWorkspace.shared.activateFileViewerSelecting([store.url]) }

    /// Also what the warning on the tile does.
    func save() {
        guard !isDemo, loadError == nil else { return }
        do {
            try store.save(items)
            saveError = nil
        } catch {
            saveError = "Not saved. \(error.localizedDescription)"
        }
    }

    func load() {
        guard !hasLoaded, !isDemo else { return }
        hasLoaded = true
        switch store.load() {
        case .items(let items): (self.items, loadError) = (items, nil)
        case .unreadable(let message): loadError = message
        }
    }

    // MARK: Lifecycle

    /// What keeps it up to date right now. Tests read these.
    var isFollowingDays: Bool { !observers.isEmpty }
    var isTicking: Bool { minuteTask != nil }

    func start() {
        guard !isStarted, !isDemo else { return }
        isStarted = true
        load()
        followClosedChoice()
    }

    func stop() {
        isStarted = false
        setVisible(false)
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        isVisible = visible
        if visible { load() } else { leave() }
        sync()
    }

    private func leave() {
        if saveError != nil { save() }
        (pageForNow, answer) = (nil, nil)
        // A half typed name survives an accidental close.
        if draft?.text.trimmed == nil { draft = nil }
        let now = clock()
        gone.removeAll { now.timeIntervalSince($0.date) > 60 }
    }

    private func followClosedChoice() {
        guard isStarted else { return }
        withObservationTracking {
            _ = preferences.values.showsWhileClosed(.countdown)
            _ = preferences.values.countdownOptions.remindsDayBefore
        } onChange: { [weak self] in
            Task { @MainActor in self?.followClosedChoice() }
        }
        sync()
    }

    private func sync() {
        let reminds = isStarted && options.remindsDayBefore
        followDays(isVisible || reminds || isStarted && preferences.values.showsWhileClosed(.countdown))
        followMornings(reminds)
        followMinutes(isVisible)
    }

    /// The system says when a new day starts, also right after sleep, so there is no timer of our own.
    private func followDays(_ follows: Bool) {
        guard follows else {
            observers.forEach(center.removeObserver)
            observers = []
            return
        }
        refresh()
        guard observers.isEmpty else { return }
        observers = [NSNotification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                if name == .NSSystemTimeZoneDidChange { NSTimeZone.resetSystemTimeZone() }
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    /// Hours and percentages move while someone looks at them.
    private func followMinutes(_ follows: Bool) {
        guard follows else {
            minuteTask?.cancel()
            minuteTask = nil
            return
        }
        guard minuteTask == nil else { return }
        minuteTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self.map({ ClockMath.nextMinuteDelay(from: $0.clock()) }) else { return }
                try? await Task.sleep(for: .seconds(delay))
                if !Task.isCancelled { self?.refresh() }
            }
        }
    }

    private func refresh() {
        now = clock()
        let zone = currentZone()
        if zone != self.zone { self.zone = zone }
        // The clock or the zone may have moved the morning.
        if morning != nil { waitForMorning() }
    }

    private func followMornings(_ follows: Bool) {
        guard follows != (morning != nil) else { return }
        if follows { waitForMorning() } else { morning?.cancel(); morning = nil }
    }

    private func waitForMorning() {
        morning?.cancel()
        let said = saidDay ?? defaults?.object(forKey: Self.saidKey) as? Int
        let wait = CountdownReminder.next(after: clock(), said: said, in: zone).timeIntervalSince(clock())
        morning = Task { [weak self] in
            // The notch needs a moment after jpy or the Mac started.
            try? await Task.sleep(for: .seconds(max(wait, 0) + 3), tolerance: .seconds(1))
            if !Task.isCancelled { self?.remind() }
        }
    }

    /// Split out so tests need not wait for the morning.
    func remind() {
        (now, zone) = (clock(), currentZone())
        saidDay = today.number
        defaults?.set(today.number, forKey: Self.saidKey)
        if let event = CountdownReminder.event(for: CountdownItem.arranged(items, today: today, options: options), today: today) { warn(event) }
        if morning != nil { waitForMorning() }
    }

    // MARK: Demo

    func loadDemo() {
        isDemo = true
        followDays(false)
        followMinutes(false)
        // Wednesday 14 October 2026, 8:30 in San Francisco.
        now = Date(timeIntervalSince1970: 1_791_991_800)
        zone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        (loadError, saveError, gone, draft) = (nil, nil, [], nil)
        let today = today
        items = [
            CountdownItem(title: "Lisbon", day: today.adding(12), added: today.adding(-28), icon: "airplane", tint: .cyan),
            CountdownItem(title: "Version 2 launch", day: today.adding(41), added: today.adding(-9), icon: "paperplane.fill", tint: .orange),
            CountdownItem(title: "Maya's birthday", day: WallDay(1994, 12, 3) ?? today, added: today.adding(-90), repeats: true, countsYears: true, icon: "🎂", tint: .red),
            CountdownItem(title: "Morning runs", day: today.adding(-41), added: today.adding(-41), countsUp: true, icon: "flame.fill", tint: .yellow),
        ]
    }
}
