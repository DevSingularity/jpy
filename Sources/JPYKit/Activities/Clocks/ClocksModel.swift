import AppKit
import Observation

@MainActor @Observable
final class ClocksModel: ActivityModel {
    enum Copied { case text, picture }

    private let preferences: Preferences
    @ObservationIgnored private let clockNow: () -> Date
    @ObservationIgnored private let localTimeZoneOverride: TimeZone?
    @ObservationIgnored private let use24HourOverride: Bool?
    @ObservationIgnored private var minuteTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var copiedTask: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var watch: ChoiceWatch<Bool>?
    private var isDemo = false

    private(set) var now: Date
    private(set) var localTimeZone: TimeZone
    private var systemUses24Hour: Bool
    /// The moment on the slider. nil follows the clock.
    private(set) var pickedDate: Date?
    private(set) var free = FreeTime()
    /// The block spelled out above the bands: the last one drawn or pointed at.
    private(set) var noted: DateInterval?
    /// The block being drawn right now.
    private(set) var draft: DateInterval?
    private(set) var copied: Copied?
    /// What came of asking for times, until something else is marked.
    private(set) var suggestion: String?
    /// When you have something planned. nil when jpy may not know.
    @ObservationIgnored var busy: @MainActor (DateInterval) async -> [DateInterval]? = { _ in nil }
    /// Set from the tile for this visit only. The option decides again next time.
    var fullViewForNow: ClocksOptions.FullView?
    var isAdding = false
    var searchQuery = ""

    convenience init(preferences: Preferences) {
        self.init(preferences: preferences, now: Date.init)
    }

    init(
        preferences: Preferences,
        now: @escaping () -> Date,
        localTimeZone: TimeZone? = nil,
        use24Hour: Bool? = nil
    ) {
        self.preferences = preferences
        clockNow = now
        localTimeZoneOverride = localTimeZone
        use24HourOverride = use24Hour
        self.now = now()
        self.localTimeZone = localTimeZone ?? .current
        systemUses24Hour = use24Hour ?? ClockFormat.systemUses24Hour()
    }

    // MARK: Options

    var options: ClocksOptions {
        get { preferences.values.clocksOptions }
        set { preferences.values.clocksOptions = newValue }
    }

    var places: [ClockPlace] {
        get { (options.places ?? suggested).filter { TimeZone(identifier: $0.zone) != nil } }
        set { options.places = newValue }
    }

    /// Until somebody picks. Their own time is always there, so it is not suggested as another city.
    private var suggested: [ClockPlace] { preferences.values.clocks.filter { $0 != localTimeZone.identifier }.map { ClockPlace(zone: $0) } }

    var home: ClockPlace {
        let city = options.homeName.trimmed ?? (isDemo ? "San Francisco" : ClockZones.displayCity(for: localTimeZone.identifier))
        return ClockPlace(zone: localTimeZone.identifier, city: city, label: options.homeLabel, hours: options.homeHours)
    }

    var them: ClockPlace? { places.first { $0.id == options.plannerPlace } ?? places.first }

    var uses24Hour: Bool {
        switch options.timeFormat {
        case .system: systemUses24Hour
        case .twelve: false
        case .twentyFour: true
        }
    }

    var format: ClockFormat { ClockFormat(uses24Hour: uses24Hour, locale: isDemo ? Locale(identifier: "en_US") : .current) }
    var fullView: ClocksOptions.FullView { fullViewForNow ?? options.fullView }

    // MARK: Closed notch

    var compact: CompactItem? {
        let texts = ClosedSlot.resolve([options.closedLeft, options.closedRight], places: places).compactMap(closedText)
        guard let last = texts.last else { return nil }
        let isPair = texts.count > 1
        return CompactItem(activity: .clocks, symbol: ActivityID.clocks.symbol, tint: isPair ? Theme.primary : ActivityID.clocks.tint,
                           text: last, leading: isPair ? texts.first : nil)
    }

    private func closedText(_ slot: ClosedSlot) -> String? {
        let place: ClockPlace? = switch slot {
        case .you: home
        case .place(let id): places.first { $0.id == id }
        case .automatic, .nothing: nil
        }
        guard let place else { return nil }
        let minute = ClockMath.minuteOfDay(now, in: place.timeZone)
        return "\(place.closedLabel) \(options.closedShowsPeriod ? format.time(minute: minute) : format.parts(minute: minute).time)"
    }

    // MARK: The moment

    var targetDate: Date { pickedDate ?? now }
    var isShifted: Bool { pickedDate != nil }
    var day: DateInterval { ClockMath.day(of: targetDate, in: localTimeZone) }
    var dayLabel: String { format.relativeDay(targetDate, in: localTimeZone, now: now) }
    var canGoBack: Bool { ClockMath.dayNumber(targetDate, in: localTimeZone) > ClockMath.dayNumber(now, in: localTimeZone) }

    var localEntry: ClockEntry { entry(for: home) }
    var entries: [ClockEntry] { places.map(entry) }

    func entry(for place: ClockPlace) -> ClockEntry {
        ClockMath.entry(for: place, at: targetDate, localTimeZone: localTimeZone, format: format)
    }

    func pick(_ date: Date) {
        let snapped = ClockMath.snap(date, in: day)
        if snapped != pickedDate { pickedDate = snapped }
    }

    /// Arrow keys can walk into the next day, a drag cannot.
    func step(byMinutes minutes: Int) {
        let moved = ClockMath.snap(targetDate, in: day).addingTimeInterval(Double(minutes) * 60)
        pickedDate = max(moved, ClockMath.day(of: now, in: localTimeZone).start)
    }

    func stepDay(_ days: Int) {
        guard days > 0 || canGoBack,
              let moved = Calendar.gregorian(in: localTimeZone).date(byAdding: .day, value: days, to: targetDate) else { return }
        pickedDate = ClockMath.snap(moved, in: ClockMath.day(of: moved, in: localTimeZone))
    }

    func resetToNow() {
        pickedDate = nil
        refresh()
    }

    // MARK: Free time

    func drawFree(from start: Date, to end: Date) {
        let window = day
        let edges = [start, end].map { date in
            window.start.addingTimeInterval((date.timeIntervalSince(window.start) / ClockMath.stepSeconds).rounded() * ClockMath.stepSeconds)
        }.map { min(max($0, window.start), window.end) }
        let block = DateInterval(start: edges.min()!, end: edges.max()!)
        suggestion = nil
        if block != draft { draft = block }
    }

    func finishDrawing() {
        if let draft {
            free.add(draft)
            noted = free.block(at: draft.start)
        }
        draft = nil
    }

    func pointAt(_ date: Date) {
        if let block = free.block(at: date), block != noted { (noted, suggestion) = (block, nil) }
    }

    /// Falls back to the first block of the day when the noted one is gone or on another day.
    var spokenBlock: DateInterval? {
        let blocks = free.blocks(in: day)
        return draft ?? blocks.first { $0 == noted } ?? blocks.first
    }

    func removeFree(at date: Date) {
        suggestion = nil
        if let block = free.block(at: date) { free.remove(block) }
    }

    /// For the keyboard: marks the hour from the slider on, or clears the block under it.
    func toggleFreeHour() {
        suggestion = nil
        let start = ClockMath.snap(targetDate, in: day)
        if let block = free.block(at: start) { return free.remove(block) }
        free.add(DateInterval(start: start, end: min(start.addingTimeInterval(3600), day.end)))
    }

    /// Marks the next times that suit both, ready to copy.
    func suggestTimes() async {
        let windows = TimeSuggestion.windows(from: now, in: localTimeZone)
        suggest(around: await busy(DateInterval(start: now, end: windows[windows.count - 1].end)))
    }

    /// nil when nobody could look into the calendar.
    func suggest(around planned: [DateInterval]?) {
        guard let them, free.blocks.isEmpty else { return }
        let times = TimeSuggestion.times(home: home, them: them, now: now, busy: planned ?? [])
        times.forEach { free.add($0) }
        guard let first = times.first, let last = times.last else { return suggestion = "No time in the next two weeks suits both" }
        (pickedDate, noted) = (first.start, first)
        suggestion = "Marked \(times.count == 1 ? "1 time" : "\(times.count) times") until \(format.day(last.start, in: localTimeZone))"
            + (planned == nil ? ". Your calendar was not checked" : ", around your calendar")
    }

    func clearTimes() {
        free.clear()
        (noted, suggestion) = (nil, nil)
    }

    // MARK: Sharing

    var share: ClockShare? {
        them.map { ClockShare(home: home, them: $0, moment: targetDate, blocks: free.blocks, format: format) }
    }

    func copyText(to pasteboard: NSPasteboard = Clipboard.general) {
        guard let share else { return }
        if Clipboard.write(to: pasteboard, { $0.setString(share.text, forType: .string) }) { confirm(.text) }
    }

    func copyPicture(to pasteboard: NSPasteboard = Clipboard.general) {
        guard let share, let png = ShareCard.png(share) else { return }
        if Clipboard.write(to: pasteboard, { $0.setData(png, forType: .png) }) { confirm(.picture) }
    }

    private func confirm(_ kind: Copied) {
        copied = kind
        copiedTask?.cancel()
        copiedTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled { self?.copied = nil }
        }
    }

    // MARK: Heads-up

    func shift(for place: ClockPlace) -> ClockShift? { ClockShift.upcoming(from: localTimeZone, to: place.timeZone, after: now) }

    func headsUp(for place: ClockPlace) -> String? {
        shift(for: place)?.sentence(them: place, home: localTimeZone, format: format)
    }

    // MARK: Adding and removing

    var searchResults: [ClockZoneOption] { ClockZones.search(searchQuery, excluding: Set(places.map(\.id))) }

    func previewTime(for option: ClockZoneOption) -> String { format.time(targetDate, in: option.place.timeZone) }

    func escape() -> Bool {
        guard isAdding else { return false }
        cancelAdding()
        return true
    }

    func beginAdding() {
        searchQuery = ""
        isAdding = true
    }

    func cancelAdding() {
        isAdding = false
        searchQuery = ""
    }

    func add(_ place: ClockPlace) {
        guard TimeZone(identifier: place.zone) != nil else { return }
        if !places.contains(where: { $0.id == place.id }) { places.append(place) }
        cancelAdding()
    }

    func remove(_ id: String) { places.removeAll { $0.id == id } }

    func move(_ id: String, by offset: Int) {
        guard let index = places.firstIndex(where: { $0.id == id }), places.indices.contains(index + offset) else { return }
        places.swapAt(index, index + offset)
    }

    func update(_ place: ClockPlace) {
        guard let index = places.firstIndex(where: { $0.id == place.id }), places[index] != place else { return }
        places[index] = place
    }

    // MARK: Lifecycle

    var isTicking: Bool { minuteTask != nil }

    func start() {
        guard !isStarted, !isDemo else { return }
        isStarted = true
        watch = ChoiceWatch { [preferences] in preferences.values.showsWhileClosed(.clocks) } onChange: { [weak self] _ in self?.syncTicking() }
    }

    func stop() {
        isStarted = false
        watch = nil
        setVisible(false)
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        isVisible = visible
        if !visible {
            cancelAdding()
            pickedDate = nil
            draft = nil
            suggestion = nil
            fullViewForNow = nil
        }
        syncTicking()
    }

    func loadDemo() {
        stopTicking()
        isDemo = true
        // A Wednesday: 8:30 AM in San Francisco, 11:30 AM in New York, 4:30 PM in London, 12:30 AM on Thursday in Tokyo.
        now = Date(timeIntervalSince1970: 1_791_991_800)
        localTimeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        systemUses24Hour = false
        pickedDate = nil
        free = FreeTime()
        free.add(DateInterval(start: now.addingTimeInterval(5400), duration: 5400))
        cancelAdding()
    }

    private func syncTicking() {
        guard isVisible || isStarted && preferences.values.showsWhileClosed(.clocks) else { return stopTicking() }
        refresh()
        guard minuteTask == nil else { return }
        minuteTask = Task { [weak self] in
            while !Task.isCancelled {
                // Measured from the time on screen. A wake just before the minute would otherwise skip it.
                guard let delay = self.map({ ClockMath.nextMinuteDelay(from: $0.now) }) else { return }
                try? await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(20))
                if !Task.isCancelled { self?.refresh() }
            }
        }
        // Setting the clock or landing in another country should not wait for the next minute.
        observers = [NSNotification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                NSTimeZone.resetSystemTimeZone()
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    private func stopTicking() {
        minuteTask?.cancel()
        minuteTask = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func refresh() {
        guard !isDemo else { return }
        now = clockNow()
        let zone = localTimeZoneOverride ?? .current, is24Hour = use24HourOverride ?? ClockFormat.systemUses24Hour()
        if zone != localTimeZone { localTimeZone = zone }
        if is24Hour != systemUses24Hour { systemUses24Hour = is24Hour }
        free.dropPast(now: now)
        if let pickedDate, pickedDate < ClockMath.day(of: now, in: localTimeZone).start { self.pickedDate = nil }
    }
}
