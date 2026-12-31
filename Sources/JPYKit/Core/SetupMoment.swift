import AppKit
import CoreGraphics

/// When a setup comes into use by itself.
struct SetupMoment: Codable, Equatable {
    enum Kind: String, Codable { case display, hours }

    var kind: Kind
    /// Hours of a weekday, for `hours` only.
    var from = 9
    var until = 18

    func isNow(_ date: Date, hasDisplay: Bool, calendar: Calendar) -> Bool {
        switch kind {
        case .display: hasDisplay
        case .hours: !calendar.isDateInWeekend(date) && (from..<until).contains(calendar.component(.hour, from: date))
        }
    }

    init(kind: Kind, from: Int = 9, until: Int = 18) { (self.kind, self.from, self.until) = (kind, from, until) }

    /// Hours that end before they start would stop jpy at every start, so a damaged file or somebody else's gets the usual ones.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try values.decode(Kind.self, forKey: .kind))
        let from = try values.decode(Int.self, forKey: .from), until = try values.decode(Int.self, forKey: .until)
        if from >= 0, until <= 24, from < until { (self.from, self.until) = (from, until) }
    }

    var text: String {
        switch kind {
        case .display: "By itself with an external display"
        case .hours: "By itself on weekdays, \(Self.name(ofHour: from)) to \(Self.name(ofHour: until))"
        }
    }

    static func name(ofHour hour: Int) -> String {
        if hour == 24 { return "midnight" }
        let date = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}

/// The setup that came by itself, and the one it took over from.
struct SetupVisit: Codable, Equatable {
    var setup: Setup.ID
    var before: Setup.ID?
}

extension PreferenceValues {
    /// The first in the list wins.
    func setupDue(at date: Date, hasDisplay: Bool, calendar: Calendar) -> Setup.ID? {
        setups.first { $0.moment?.isNow(date, hasDisplay: hasDisplay, calendar: calendar) == true }?.id
    }

    /// Only the start and the end of a moment switch anything, so what you choose in between stays. True when another setup is in use now.
    mutating func followMoment(_ due: Setup.ID?) -> Bool {
        guard due != setupVisit?.setup else { return false }
        var home = activeSetup
        if let visit = setupVisit, visit.setup == activeSetup {
            home = setups.first { $0.id == visit.before && $0.id != visit.setup }?.id ?? setups.first { $0.moment == nil }?.id
        }
        setupVisit = due.map { SetupVisit(setup: $0, before: home == $0 ? nil : home) }
        // Pages that are in no setup would be gone for good.
        guard activeSetup != nil, let next = due ?? home, next != activeSetup else { return false }
        switchTo(next)
        return true
    }
}

/// Watches the displays and the clock, only while a setup asks for it.
@MainActor
final class SetupSwitcher {
    nonisolated static let settling = Duration.seconds(2)
    nonisolated static let returning = Duration.seconds(15)

    private let preferences: Preferences
    private let hasDisplay: @MainActor () -> Bool?
    private let now: () -> Date
    private let settling: Duration
    private let returning: Duration
    /// The open panel must not change under the pointer.
    private let isBusy: () -> Bool
    private let onSwitch: (Setup) -> Void
    private var watch: ChoiceWatch<Choices>?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var looking: Task<Void, Never>?
    private var nextHour: Task<Void, Never>?

    private struct Choices: Equatable {
        var moments: [SetupMoment?]
        var isBusy: Bool
    }

    init(preferences: Preferences, hasDisplay: @escaping @MainActor () -> Bool? = SetupSwitcher.hasExternalDisplay, now: @escaping () -> Date = Date.init,
         settling: Duration = SetupSwitcher.settling, returning: Duration = SetupSwitcher.returning, isBusy: @escaping () -> Bool, onSwitch: @escaping (Setup) -> Void) {
        self.preferences = preferences
        self.hasDisplay = hasDisplay
        self.now = now
        self.settling = settling
        self.returning = returning
        self.isBusy = isBusy
        self.onSwitch = onSwitch
    }

    deinit { for (center, token) in observers { center.removeObserver(token) } }

    var isWatching: Bool { !observers.isEmpty }

    func start() {
        watch = ChoiceWatch { [preferences, isBusy] in Choices(moments: preferences.values.setups.map(\.moment), isBusy: isBusy()) } onChange: { [weak self] _ in self?.sync() }
    }

    private func sync() {
        let wants = preferences.values.setups.contains { $0.moment != nil } || preferences.values.setupVisit != nil
        if wants, observers.isEmpty {
            observe(.default, [NSApplication.didChangeScreenParametersNotification, .NSSystemClockDidChange, .NSSystemTimeZoneDidChange])
            observe(NSWorkspace.shared.notificationCenter, [NSWorkspace.didWakeNotification])
        } else if !wants {
            for (center, token) in observers { center.removeObserver(token) }
            observers = []
        }
        look()
    }

    private func observe(_ center: NotificationCenter, _ names: [Notification.Name]) {
        observers += names.map { name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } })
        }
    }

    /// Displays come and go for a moment when the Mac wakes, so the last answer counts. Some take many seconds to come back,
    /// so one that is gone gets longer, and every change starts the wait again.
    private func look() {
        looking?.cancel()
        nextHour?.cancel()
        guard isWatching else { return }
        looking = Task { [weak self, settling, returning] in
            try? await Task.sleep(for: settling)
            if !Task.isCancelled, self?.missesDisplay == true { try? await Task.sleep(for: returning) }
            guard !Task.isCancelled, let self else { return }
            follow()
            planHour()
        }
    }

    /// The setup in use came with a display that is not there now.
    private var missesDisplay: Bool {
        let values = preferences.values
        return hasDisplay() != true && values.setups.contains { $0.id == values.setupVisit?.setup && $0.moment?.kind == .display }
    }

    private func follow() {
        guard !isBusy(), let hasDisplay = hasDisplay() else { return }
        var values = preferences.values
        let isSwitched = values.followMoment(values.setupDue(at: now(), hasDisplay: hasDisplay, calendar: .current))
        if values != preferences.values { preferences.values = values }
        if isSwitched, let setup = values.setups.first(where: { $0.id == values.activeSetup }) { onSwitch(setup) }
    }

    /// One sleep until the next full hour, only for a setup with hours.
    private func planHour() {
        guard preferences.values.setups.contains(where: { $0.moment?.kind == .hours }),
              let next = Calendar.current.nextDate(after: now(), matching: DateComponents(minute: 0, second: 0), matchingPolicy: .nextTime) else { return }
        nextHour = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSince(self?.now() ?? next), 0) + 0.5), tolerance: .seconds(5))
            if !Task.isCancelled { self?.look() }
        }
    }

    /// nil while no display is there at all, as in sleep.
    static func hasExternalDisplay() -> Bool? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        let displays = NSScreen.screens.compactMap { $0.deviceDescription[key] as? CGDirectDisplayID }
        return displays.isEmpty ? nil : displays.contains { CGDisplayIsBuiltin($0) == 0 }
    }
}
