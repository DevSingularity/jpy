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
    enum Span: Hashable, CaseIterable {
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

    struct Session: Equatable {
        var span: Span
        var end: Date?
    }

    private(set) var session: Session?
    private(set) var keepsDisplayOn: Bool
    private(set) var wasRefused = false
    /// Refreshed on the minute while on.
    private(set) var now = Date()

    @ObservationIgnored private let power: any PowerAsserting
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var assertion: UInt32?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var isDemo = false

    static let displayKey = "tools.keepsDisplayOn"

    init(power: any PowerAsserting = SystemPower(), defaults: UserDefaults?) {
        self.power = power
        self.defaults = defaults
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

    /// Split out so tests can use a short session.
    func begin(_ session: Session) {
        guard !isDemo, renewAssertion() else { return }
        self.session = session
        now = Date()
        plan()
    }

    func turnOff() {
        watch?.cancel()
        session = nil
        if let assertion { power.release(assertion) }
        assertion = nil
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
            let wait = left.truncatingRemainder(dividingBy: 60)
            try? await Task.sleep(for: .seconds((wait < 0.02 ? min(left, 60) : wait) + 0.01), tolerance: .milliseconds(100))
            if !Task.isCancelled { self?.check() }
        }
    }

    // MARK: Text

    /// "1h 20m", or "On" without an end. nil while off.
    var timeLeft: String? {
        guard let session else { return nil }
        guard let end = session.end else { return "On" }
        return Self.text(end.timeIntervalSince(now))
    }

    var fractionLeft: Double? {
        guard let end = session?.end, let seconds = session?.span.seconds else { return nil }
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
        session = Session(span: .twoHours, end: now + 4800)
    }
}
