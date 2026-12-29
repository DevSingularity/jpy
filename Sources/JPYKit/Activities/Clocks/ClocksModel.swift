import Foundation
import Observation

@MainActor @Observable
final class ClocksModel: ActivityModel {
    private let preferences: Preferences
    @ObservationIgnored private let clockNow: () -> Date
    @ObservationIgnored private let localTimeZoneOverride: TimeZone?
    @ObservationIgnored private let use24HourOverride: Bool?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isDemo = false

    private(set) var now: Date
    var offsetMinutes = 0
    var isAdding = false
    var searchQuery = ""

    init(preferences: Preferences) {
        self.preferences = preferences
        self.clockNow = Date.init
        self.localTimeZoneOverride = nil
        self.use24HourOverride = nil
        self.now = Date()
    }

    init(
        preferences: Preferences,
        now: @escaping () -> Date,
        localTimeZone: TimeZone? = nil,
        use24Hour: Bool? = nil
    ) {
        self.preferences = preferences
        self.clockNow = now
        self.localTimeZoneOverride = localTimeZone
        self.use24HourOverride = use24Hour
        self.now = now()
    }

    var compact: CompactItem? { nil }

    var localTimeZone: TimeZone {
        if isDemo { return TimeZone(identifier: "America/Los_Angeles") ?? .current }
        return localTimeZoneOverride ?? .current
    }

    var uses24Hour: Bool {
        if isDemo { return false }
        return use24HourOverride ?? ClockMath.uses24HourClock()
    }

    var targetDate: Date {
        ClockMath.shiftedDate(from: now, offsetMinutes: offsetMinutes)
    }

    var isShifted: Bool { offsetMinutes != 0 }

    var localEntry: ClockEntry {
        ClockMath.entry(
            timeZone: localTimeZone,
            city: localCityName,
            at: targetDate,
            localTimeZone: localTimeZone,
            isLocal: true,
            use24Hour: uses24Hour
        )
    }

    var localCityName: String {
        if isDemo { return "San Francisco" }
        return ClockZones.displayCity(for: localTimeZone.identifier)
    }

    var entries: [ClockEntry] {
        preferences.values.clocks.compactMap { identifier in
            ClockMath.entry(
                identifier: identifier,
                at: targetDate,
                localTimeZone: localTimeZone,
                isLocal: false,
                use24Hour: uses24Hour
            )
        }
    }

    var searchResults: [ClockZoneOption] {
        ClockZones.search(searchQuery, excluding: Set(preferences.values.clocks), limit: 6)
    }

    func previewTime(for identifier: String) -> String? {
        ClockMath.entry(
            identifier: identifier,
            at: targetDate,
            localTimeZone: localTimeZone,
            use24Hour: uses24Hour
        ).map { entry in
            entry.periodText.map { "\(entry.timeText) \($0)" } ?? entry.timeText
        }
    }

    func setOffset(minutes: Double) {
        let snapped = ClockMath.snap(minutes: minutes)
        if snapped != offsetMinutes { offsetMinutes = snapped }
    }

    func stepOffset(byMinutes delta: Int) {
        setOffset(minutes: Double(offsetMinutes + delta))
    }

    func resetToNow() {
        offsetMinutes = 0
        if !isDemo { now = clockNow() }
    }

    func beginAdding() {
        searchQuery = ""
        isAdding = true
    }

    func cancelAdding() {
        isAdding = false
        searchQuery = ""
    }

    func addZone(_ identifier: String) {
        guard TimeZone(identifier: identifier) != nil else { return }
        if !preferences.values.clocks.contains(identifier) {
            preferences.values.clocks.append(identifier)
        }
        cancelAdding()
    }

    func removeZone(_ identifier: String) {
        preferences.values.clocks.removeAll { $0 == identifier }
    }

    func start() {}

    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            guard !isDemo else { return }
            now = clockNow()
            scheduleNextMinute()
        } else {
            timerTask?.cancel()
            timerTask = nil
            isAdding = false
            searchQuery = ""
        }
    }

    func stop() {
        setVisible(false)
    }

    func loadDemo() {
        isDemo = true
        timerTask?.cancel()
        timerTask = nil
        // Wednesday 2026-10-14 15:30 UTC: LA 8:30 AM, NY 11:30 AM (work), London 4:30 PM (work), Tokyo 12:30 AM +1.
        now = ISO8601DateFormatter().date(from: "2026-10-14T15:30:00Z") ?? Date()
        offsetMinutes = 0
        isAdding = false
        searchQuery = ""
    }

    private func scheduleNextMinute() {
        timerTask?.cancel()
        guard isVisible, !isDemo else { return }
        let delay = ClockMath.nextMinuteDelay(from: clockNow())
        timerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, self.isVisible, !self.isDemo else { return }
            self.now = self.clockNow()
            self.scheduleNextMinute()
        }
    }
}
