import AppKit
import Foundation
import Observation

struct Page: Codable, Identifiable, Equatable {
    var id = UUID()
    var left: ActivityID
    var right: ActivityID?
}

enum TemperatureUnit: String, Codable, CaseIterable {
    case celsius, fahrenheit
}

struct Place: Codable, Equatable, Identifiable {
    var name: String
    var region: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(latitude),\(longitude)" }
}

enum DisplayChoice: String, Codable, CaseIterable {
    case notch, main, every
}

struct HotKey: Codable, Equatable {
    var keyCode: UInt16
    private var flags: UInt

    init(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        flags = modifiers.intersection([.command, .option, .control, .shift]).rawValue
    }

    var modifiers: NSEvent.ModifierFlags { .init(rawValue: flags) }
}

struct PreferenceValues: Codable, Equatable {
    static let pageLimit = 8
    static let closedLimit = 3
    static let headerLimit = 4

    var pages: [Page] = [
        Page(left: .calendar, right: .weather),
        Page(left: .timer, right: .system),
        Page(left: .agents, right: nil),
        Page(left: .shelf, right: .mirror),
    ]
    var pinned: [ActivityID] = [.clipboard]
    /// Order in which running activities claim the closed notch.
    var compactOrder: [ActivityID] = [.timer, .agents, .calendar]
    var opensOnHover = true
    var hoverDelay = 0.12
    /// Felt only with a finger on the trackpad.
    var tapsTrackpad = true
    /// The closed notch grows when a file is dragged close to it.
    var growsForFiles = true
    /// Added to the hardware notch height.
    var notchHeightAdjustment = 0.0
    /// Height of the drawn island on displays without a notch.
    var flatHeight = 30.0
    var showsHUD = true
    /// Handles the media keys itself so the system overlay stays hidden. Needs Accessibility.
    var replacesSystemHUD = false
    var showsChargingHUD = true
    var places: [Place] = [.local]
    var placeIndex = 0
    var temperatureUnit: TemperatureUnit = Locale.current.measurementSystem == .us ? .fahrenheit : .celsius
    var hiddenCalendars: Set<String> = []
    var timerSound = true
    var calmMotion = false
    var hidesInFullscreen = true
    /// A meeting that starts and a timer that ended still show there.
    var showsAlertsInFullscreen = true
    var display = DisplayChoice.notch
    /// Without a camera to hide, a closed notch with nothing to show leaves only a line at the edge.
    var tucksAway = false
    /// The closed notch grows to the left only, away from menu bar icons.
    var keepsRightSideFree = false
    var focusMinutes = 25
    var breakMinutes = 5
    /// EventKit identifier. nil uses the system default.
    var newEventCalendar: String?
    /// Time zone identifiers.
    var clocks = ["America/New_York", "Europe/London", "Asia/Tokyo"]
    var clipboardDays = 90
    /// Bundle identifiers whose copies are never kept.
    var clipboardIgnoredApps = ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.bitwarden.desktop"]
    /// Pastes into the app in front. Needs Accessibility, copies otherwise.
    var pastesDirectly = true
    var quickShortcut: HotKey? = HotKey(keyCode: 49, modifiers: [.option])
    var clipboardShortcut: HotKey? = HotKey(keyCode: 9, modifiers: [.command, .shift])
    /// Empty until someone records one.
    var actionShortcuts: [GlobalAction: HotKey] = [:]
    /// Keywords and shortcuts people gave to results of Search.
    var searchHandles: [QuickHandle] = []
    /// Words per minute.
    var prompterSpeed = 130.0
    var scriptCommand = ""
    var scriptMinutes = 5
    var pullsRepositories: [String] = []
    var checksForUpdates = false

    var calendarOptions = CalendarOptions()
    var weatherOptions = WeatherOptions()
    var timerOptions = TimerOptions()
    var shelfOptions = ShelfOptions()
    var agentsOptions = AgentsOptions()
    var systemOptions = SystemOptions()
    var mirrorOptions = MirrorOptions()
    var tasksOptions = TasksOptions()
    var pullsOptions = PullsOptions()
    var clipboardOptions = ClipboardOptions()
    var notesOptions = NotesOptions()
    var clocksOptions = ClocksOptions()
    var toolsOptions = ToolsOptions()
    var windowsOptions = WindowsOptions()
    var prompterOptions = PrompterOptions()
    var scriptOptions = ScriptOptions()
    var hudOptions = HUDOptions()
    var devicesOptions = DevicesOptions()
    var countdownOptions = CountdownOptions()
    var captureOptions = CaptureOptions()
    var standaloneOptions = StandaloneOptions()
    var appearanceOptions = AppearanceOptions()

    var setups: [Setup] = []
    var activeSetup: UUID?
    /// Set while a setup is due by itself.
    var setupVisit: SetupVisit?
}

extension PreferenceValues {
    /// Only components in this set run.
    var inUse: Set<ActivityID> {
        Set(pages.flatMap { [$0.left, $0.right].compactMap { $0 } } + pinned + compactOrder)
    }

    /// The clipboard shortcuts work without the component on a page.
    var running: Set<ActivityID> {
        clipboardShortcut == nil && clipboardOptions.pasteNextShortcut == nil ? inUse : inUse.union([.clipboard])
    }

    func isOnPage(_ activity: ActivityID) -> Bool {
        pages.contains { $0.left == activity || $0.right == activity }
    }

    /// What makes room when one more is shown while closed.
    func replacedWhileClosed(by activity: ActivityID) -> ActivityID? {
        showsWhileClosed(activity) || compactOrder.count < Self.closedLimit ? nil : compactOrder.last
    }

    func showsWhileClosed(_ activity: ActivityID) -> Bool { compactOrder.contains(activity) }

    mutating func setShowsWhileClosed(_ activity: ActivityID, _ shows: Bool) {
        compactOrder.removeAll { $0 == activity }
        if shows { compactOrder = [activity] + compactOrder.prefix(Self.closedLimit - 1) }
    }

    var hasRoom: Bool { pages.count < Self.pageLimit || pages.contains { $0.right == nil && $0.left != .agents } }

    /// Fills a free half before adding a page. Agents keeps its whole page.
    mutating func add(_ activity: ActivityID) {
        guard !isOnPage(activity) else { return }
        if activity != .agents, let index = pages.lastIndex(where: { $0.right == nil && $0.left != .agents }) {
            pages[index].right = activity
        } else if pages.count < Self.pageLimit {
            pages.append(Page(left: activity, right: nil))
        }
    }

    mutating func remove(_ activity: ActivityID) {
        takeOffPages(activity)
        pinned.removeAll { $0 == activity }
        compactOrder.removeAll { $0 == activity }
    }

    mutating func takeOffPages(_ activity: ActivityID) {
        pages = pages.compactMap { page in
            var page = page
            if page.right == activity { page.right = nil }
            guard page.left == activity else { return page }
            guard let right = page.right else { return nil }
            page.left = right
            page.right = nil
            return page
        }
        // One page always stays, so there is something to open.
        if pages.isEmpty { pages = [Page(left: activity == .calendar ? .timer : .calendar, right: nil)] }
    }
}

@MainActor @Observable
final class Preferences {
    var values: PreferenceValues { didSet { if values != oldValue { save() } } }
    /// False while the display is off, the Mac is locked or an app fills every screen. The notch keeps it right.
    var isNotchSeen = true
    /// Low Power Mode. What the closed notch shows may then be a little older.
    var savesPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Whether the closed notch has to be kept current. Nobody can see it at times, and then nothing is read for it.
    func followsWhileClosed(_ activity: ActivityID) -> Bool { isNotchSeen && values.showsWhileClosed(activity) }

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var saving: Task<Void, Never>?
    nonisolated static let key = "preferences"

    /// Pass nil to keep everything in memory.
    init(defaults: UserDefaults?) {
        self.defaults = defaults
        values = Self.decode(defaults?.data(forKey: Self.key))
    }

    /// Waits a moment, so dragging a slider writes once.
    private func save() {
        guard defaults != nil, saving == nil else { return }
        saving = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { self?.flush() }
        }
    }

    func flush() {
        guard saving != nil else { return }
        saving?.cancel()
        saving = nil
        defaults?.set(Self.encode(values), forKey: Self.key)
    }

    /// Writes cleared optionals as null. Left out, they would come back as their default.
    nonisolated static func encode(_ values: PreferenceValues) -> Data? {
        guard let saved = object(values), let base = object(PreferenceValues()) else { return nil }
        return try? JSONSerialization.data(withJSONObject: markingCleared(saved, against: base))
    }

    private nonisolated static func markingCleared(_ saved: [String: Any], against base: [String: Any]) -> [String: Any] {
        base.reduce(into: saved) { result, entry in
            if let old = entry.value as? [String: Any], let new = saved[entry.key] as? [String: Any] {
                result[entry.key] = markingCleared(new, against: old)
            } else if saved[entry.key] == nil {
                result[entry.key] = NSNull()
            }
        }
    }

    /// Lays saved keys over the defaults so adding a preference never resets the others.
    nonisolated static func decode(_ data: Data?) -> PreferenceValues {
        let fallback = PreferenceValues()
        guard let data, let base = object(fallback),
              let saved = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).map(withoutUnknownComponents)
        else { return fallback }
        // One unreadable value only loses itself, also inside a component's options.
        func isReadable(_ part: [String: Any]) -> Bool { self.values(from: overlay(part, on: base)) != nil }
        func readable() -> [String: Any] {
            saved.reduce(into: [:]) { result, entry in
                if isReadable([entry.key: entry.value]) {
                    result[entry.key] = entry.value
                } else if let options = entry.value as? [String: Any] {
                    result[entry.key] = options.filter { isReadable([entry.key: [$0.key: $0.value]]) }
                }
            }
        }
        var values = values(from: overlay(saved, on: base)) ?? values(from: overlay(readable(), on: base)) ?? fallback
        if values.pages.isEmpty { values.pages = fallback.pages }
        // Saved before this option existed, when volume and brightness always came with the rest.
        if saved["showsHUD"] != nil, (saved["hudOptions"] as? [String: Any])?["showsLevels"] == nil { values.hudOptions.showsLevels = true }
        return values
    }

    /// A component this version does not have only loses its own place, not every page.
    private nonisolated static func withoutUnknownComponents(_ saved: [String: Any]) -> [String: Any] {
        func known(_ name: Any?) -> String? { (name as? String).flatMap(ActivityID.init)?.rawValue }
        var saved = saved
        if let pages = saved["pages"] as? [[String: Any]] {
            saved["pages"] = pages.compactMap { page in
                let halves = [page["left"], page["right"]].compactMap(known)
                guard let left = halves.first else { return nil as [String: Any]? }
                return page.merging(["left": left, "right": halves.count > 1 ? halves[1] : NSNull()]) { $1 }
            }
        }
        for key in ["pinned", "compactOrder"] {
            if let names = saved[key] as? [Any] { saved[key] = names.compactMap(known) }
        }
        return saved
    }

    nonisolated static func object(_ values: PreferenceValues) -> [String: Any]? {
        (try? JSONEncoder().encode(values)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    private nonisolated static func values(from object: [String: Any]) -> PreferenceValues? {
        guard isReasonable(object) else { return nil }
        return (try? JSONSerialization.data(withJSONObject: object)).flatMap { try? JSONDecoder().decode(PreferenceValues.self, from: $0) }
    }

    /// Minutes become seconds in many places, and a number near the largest one would stop the app at every start.
    nonisolated static func isReasonable(_ value: Any) -> Bool {
        switch value {
        case let number as NSNumber: abs(number.doubleValue) <= 1e12
        case let object as [String: Any]: object.values.allSatisfy(isReasonable)
        case let list as [Any]: list.allSatisfy(isReasonable)
        default: true
        }
    }

    private nonisolated static func overlay(_ saved: [String: Any], on base: [String: Any]) -> [String: Any] {
        base.merging(saved) { old, new in
            guard let old = old as? [String: Any], let new = new as? [String: Any] else { return new }
            return overlay(new, on: old)
        }
    }
}
