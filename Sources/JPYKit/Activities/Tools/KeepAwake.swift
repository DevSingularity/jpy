import AppKit
import IOKit.pwr_mgt
import Observation

/// The system's "do not sleep" switch, behind a protocol so tests never touch it.
protocol PowerAsserting {
    /// nil when macOS refuses.
    func create(keepsDisplayOn: Bool) -> UInt32?
    func release(_ id: UInt32)
}

struct SystemPower: PowerAsserting {
    func create(keepsDisplayOn: Bool) -> UInt32? {
        var id = IOPMAssertionID(0)
        let type = keepsDisplayOn ? kIOPMAssertionTypePreventUserIdleDisplaySleep : kIOPMAssertionTypePreventUserIdleSystemSleep
        let result = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Keep awake in jpy" as CFString, &id)
        return result == kIOReturnSuccess ? id : nil
    }

    func release(_ id: UInt32) { IOPMAssertionRelease(id) }
}

@MainActor @Observable
final class KeepAwake {
    enum Span: String, Codable, CaseIterable {
        case half, hour, twoHours, endless

        var seconds: TimeInterval? {
            switch self {
            case .half: 1800
            case .hour: 3600
            case .twoHours: 7200
            case .endless: nil
            }
        }

        var title: String {
            switch self {
            case .half: "30m"
            case .hour: "1h"
            case .twoHours: "2h"
            case .endless: "∞"
            }
        }

        var spoken: String {
            switch self {
            case .half: "30 minutes"
            case .hour: "1 hour"
            case .twoHours: "2 hours"
            case .endless: "Until turned off"
            }
        }
    }

    /// Something that ends a session, instead of a time.
    enum Reason: Equatable {
        case app(RunningApp), plugged

        var text: String {
            switch self {
            case .app(let app): "While \(app.name) runs"
            case .plugged: "While plugged in"
            }
        }
    }

    struct Session: Equatable {
        /// nil when a time of day or a reason ends it.
        var span: Span?
        var end: Date?
        var reason: Reason?
        /// How long it was at the start, for one until a time of day.
        var length: TimeInterval?
    }

    private(set) var session: Session?
    private(set) var keepsDisplayOn: Bool
    private(set) var wasRefused = false
    /// Why the last session ended, until the next one starts.
    private(set) var stoppedByBattery = false
    /// Refreshed on the minute while on and shown.
    private(set) var now = Date()

    /// What it can wait for. Kept up to date while shown.
    private(set) var apps: [RunningApp] = []
    private(set) var isPluggedIn = false
    @ObservationIgnored private var isVisible = false

    /// Percent on battery below which it stops. Zero means never.
    @ObservationIgnored var batteryFloor = 0 { didSet { if batteryFloor != oldValue { watchBattery() } } }
    /// A locked Mac may sleep. The session goes on once it is unlocked.
    @ObservationIgnored var sleepsWhileLocked = false { didSet { if sleepsWhileLocked != oldValue { watchLock() } } }
    @ObservationIgnored private var isLocked = false
    @ObservationIgnored private var lockWatch: [NSObjectProtocol] = []
    /// Off, it sleeps straight through to the end.
    @ObservationIgnored var showsTime = false { didSet { if showsTime != oldValue, !isDemo { check() } } }

    @ObservationIgnored private let power: any PowerAsserting
    @ObservationIgnored private let battery: any BatteryReading
    @ObservationIgnored private let running: any RunningApps
    @ObservationIgnored private let defaults: UserDefaults?
    /// The one that hears when the Mac is locked.
    @ObservationIgnored private let center: NotificationCenter
    @ObservationIgnored private var assertion: UInt32?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isDemo = false

    static let displayKey = "tools.keepsDisplayOn"

    init(power: any PowerAsserting = SystemPower(), battery: any BatteryReading = Battery(), running: any RunningApps = WorkspaceApps(), defaults: UserDefaults?,
         center: NotificationCenter = DistributedNotificationCenter.default()) {
        self.power = power
        self.battery = battery
        self.running = running
        self.defaults = defaults
        self.center = center
        keepsDisplayOn = defaults?.object(forKey: Self.displayKey) as? Bool ?? false
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.turnOff() }
            },
            center.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.check() }
            },
        ]
    }

    func stop() {
        turnOff()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    func turnOn(_ span: Span) { begin(Session(span: span, end: span.seconds.map { Date() + $0 })) }

    /// A time of day, such as six in the evening.
    func turnOn(until end: Date) {
        let length = end.timeIntervalSinceNow
        guard length > 0 else { return }
        begin(Session(end: end, length: length))
    }

    /// The next full hours, to choose one.
    nonisolated static func hours(after now: Date, calendar: Calendar = .current) -> [Date] {
        var hours: [Date] = []
        while hours.count < 12, let next = calendar.nextDate(after: hours.last ?? now, matching: DateComponents(minute: 0), matchingPolicy: .nextTime) { hours.append(next) }
        return hours
    }

    nonisolated static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Only for something that is true now, so it cannot start and never end.
    func turnOn(while reason: Reason) {
        guard isTrue(reason) else { return }
        begin(Session(reason: reason))
    }

    private func isTrue(_ reason: Reason) -> Bool {
        switch reason {
        case .app(let app): running.all.contains { $0.id == app.id }
        case .plugged: battery.isPluggedIn
        }
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo, visible != isVisible else { return }
        isVisible = visible
        follow()
    }

    /// Listens to apps and power only while something shows them or a session depends on them.
    private func follow() {
        guard !isDemo else { return }
        var needsApps = isVisible
        if case .app = session?.reason { needsApps = true }
        if needsApps {
            running.listen { [weak self] in self?.appsChanged() }
            appsChanged()
        } else {
            running.stopListening()
        }
        watchBattery()
        watchLock()
    }

    static let locked = Notification.Name("com.apple.screenIsLocked"), unlocked = Notification.Name("com.apple.screenIsUnlocked")

    /// Listens only while a session could be paused.
    private func watchLock() {
        guard !isDemo else { return }
        if sleepsWhileLocked, session != nil {
            guard lockWatch.isEmpty else { return }
            lockWatch = [Self.locked, Self.unlocked].map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.lockChanged(to: name == Self.locked) }
                }
            }
        } else {
            lockWatch.forEach(center.removeObserver)
            lockWatch = []
            lockChanged(to: false)
        }
    }

    private func lockChanged(to locked: Bool) {
        guard locked != isLocked else { return }
        isLocked = locked
        guard session != nil else { return }
        if locked {
            if let assertion { power.release(assertion) }
            assertion = nil
        } else if !renewAssertion() {
            turnOff()
        }
    }

    private func appsChanged() {
        apps = running.all
        if case .app(let app) = session?.reason, !apps.contains(where: { $0.id == app.id }) { turnOff() }
    }

    /// Split out so tests can use a short session.
    func begin(_ session: Session) {
        guard !isDemo else { return }
        guard !isBatteryLow else { return stopForBattery() }
        guard renewAssertion() else { return }
        stoppedByBattery = false
        self.session = session
        now = Date()
        plan()
        follow()
    }

    private var isBatteryLow: Bool { batteryFloor > 0 && battery.charge.map { $0 < batteryFloor } == true }

    /// Listens only while there is a session to stop, or someone looks.
    private func watchBattery() {
        guard !isDemo else { return }
        let hasFloor = session != nil && batteryFloor > 0
        guard hasFloor || isVisible || session?.reason == .plugged else { return battery.stopListening() }
        battery.listen { [weak self] in self?.powerChanged() }
        powerChanged()
    }

    private func powerChanged() {
        if session != nil, isBatteryLow { stopForBattery() }
        let isPluggedIn = battery.isPluggedIn
        // Every percent calls back, so only news is passed on.
        if isPluggedIn != self.isPluggedIn { self.isPluggedIn = isPluggedIn }
        if session?.reason == .plugged, !isPluggedIn { turnOff() }
    }

    private func stopForBattery() {
        turnOff()
        (stoppedByBattery, wasRefused) = (true, false)
    }

    func turnOff() {
        watch?.cancel()
        session = nil
        stoppedByBattery = false
        if let assertion { power.release(assertion) }
        assertion = nil
        follow()
    }

    func setKeepsDisplayOn(_ on: Bool) {
        guard on != keepsDisplayOn else { return }
        keepsDisplayOn = on
        guard !isDemo else { return }
        defaults?.set(on, forKey: Self.displayKey)
        if session != nil, !renewAssertion() { turnOff() }
    }

    /// Takes the new assertion before giving back the old one, so there is no gap.
    private func renewAssertion() -> Bool {
        guard !isLocked else { return true }
        let new = power.create(keepsDisplayOn: keepsDisplayOn)
        wasRefused = new == nil
        guard let new else { return false }
        if let assertion { power.release(assertion) }
        assertion = new
        return true
    }

    /// Ends an expired session, or plans again after the clock changed.
    private func check() {
        now = Date()
        guard let session else { return }
        if let end = session.end, end <= now { turnOff() } else { plan() }
    }

    private func plan() {
        watch?.cancel()
        guard let end = session?.end else { return }
        watch = Task { [weak self] in
            let left = max(0, end.timeIntervalSinceNow)
            // The next change of the shown minute, or the end.
            let minute = left.truncatingRemainder(dividingBy: 60)
            let wait = self?.showsTime == false ? left : minute < 0.02 ? min(left, 60) : minute
            try? await Task.sleep(for: .seconds(wait + 0.01), tolerance: .milliseconds(100))
            if !Task.isCancelled { self?.check() }
        }
    }

    // MARK: Text

    /// Why it is off, when that was not your doing.
    var trouble: String? {
        if wasRefused { return "Could not start" }
        return stoppedByBattery ? "Battery low" : nil
    }

    /// What ends it, when that is not one of the usual lengths.
    var ending: String? {
        if let reason = session?.reason { return reason.text }
        guard session?.length != nil, let end = session?.end else { return nil }
        return "Until \(Self.time(end))"
    }

    /// "1h 20m", or "On" without an end. nil while off.
    var timeLeft: String? {
        guard let session else { return nil }
        guard let end = session.end else { return "On" }
        return Self.text(end.timeIntervalSince(now))
    }

    var spokenLeft: String {
        guard let end = session?.end else { return "Keep awake is on" }
        let minutes = max(1, (end.timeIntervalSince(now) / 60).rounded(.up))
        return "Awake for \(Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))"
    }

    var fractionLeft: Double? {
        guard let end = session?.end, let seconds = session?.span?.seconds ?? session?.length else { return nil }
        return min(max(end.timeIntervalSince(now) / seconds, 0), 1)
    }

    nonisolated static func text(_ seconds: TimeInterval) -> String {
        let minutes = max(1, Int((seconds / 60).rounded(.up)))
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }

    func loadDemo() {
        isDemo = true
        now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        keepsDisplayOn = true
        isPluggedIn = true
        apps = [RunningApp(id: 1, name: "Final Cut Pro"), RunningApp(id: 2, name: "Safari")]
        session = Session(span: .twoHours, end: now + 4800)
    }
}
