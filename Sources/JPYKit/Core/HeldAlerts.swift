import AppKit

/// Says one alert after another, and keeps back what comes during a focus round or while nobody can see the notch.
@MainActor
final class HeldAlerts {
    /// More would be a lecture. The newest ones stay.
    static let limit = 3
    /// What was news in the evening can be wrong in the morning.
    static let shelfLife: TimeInterval = 8 * 3600
    /// Displays, and windows that leave full screen, take a moment to settle.
    static let settling: [Duration] = [.zero, .seconds(1.5), .seconds(2.5)]
    /// What can bring the closed notch back into sight.
    static let sights: [(center: NotificationCenter, name: Notification.Name)] = [
        NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification,
        NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
    ].map { (NSWorkspace.shared.notificationCenter, $0) } + [
        (DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsUnlocked")),
        (.default, NSApplication.didChangeScreenParametersNotification),
    ]

    private(set) var waiting: [(event: HUDEvent, seconds: Double, since: Date)] = []
    /// A focus round is on.
    var isHolding = false { didSet { if isHolding != oldValue { changed() } } }
    /// The open panel hides what the closed notch would say.
    var isCovered = false { didSet { if isCovered != oldValue { changed() } } }
    private let show: (HUDEvent, Double) -> Void
    /// False while the Mac is locked or every display is in full screen.
    private let canBeSeen: () -> Bool
    /// Between two of them, so they do not run into each other.
    private let pause: Duration
    private let sights: [(center: NotificationCenter, name: Notification.Name)]
    private let clock: () -> Date
    private var current: HUDEvent?
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var looking: Task<Void, Never>?
    var isWatching: Bool { !observers.isEmpty }

    init(pause: Duration = .milliseconds(400), sights: [(center: NotificationCenter, name: Notification.Name)]? = nil,
         clock: @escaping () -> Date = { Date() }, canBeSeen: @escaping () -> Bool = { true }, show: @escaping (HUDEvent, Double) -> Void) {
        (self.pause, self.sights, self.clock, self.canBeSeen, self.show) = (pause, sights ?? Self.sights, clock, canBeSeen, show)
    }

    func say(_ event: HUDEvent, for seconds: Double) {
        guard event != current else { return }
        waiting.removeAll { $0.event == event }
        waiting = (waiting + [(event, seconds, clock())]).suffix(Self.limit)
        sayNext()
    }

    /// One turn later, because a round can end in the same moment as the panel opens.
    private func changed() { Task { [weak self] in self?.sayNext() } }

    private func sayNext() {
        guard current == nil, !isHolding, !isCovered else { return }
        let now = clock()
        waiting.removeAll { now.timeIntervalSince($0.since) > Self.shelfLife }
        guard !waiting.isEmpty else { return watch(false) }
        guard canBeSeen() else { return watch(true) }
        watch(false)
        let (event, seconds, _) = waiting.removeFirst()
        current = event
        show(event, seconds)
        Task { [weak self, pause] in
            try? await Task.sleep(for: .seconds(seconds) + pause)
            self?.current = nil
            self?.sayNext()
        }
    }

    /// Only while something waits for it.
    private func watch(_ isOn: Bool) {
        guard isOn != isWatching else { return }
        if !isOn {
            observers.forEach { $0.center.removeObserver($0.token) }
            observers = []
            return
        }
        observers = sights.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } })
        }
    }

    /// Also called when an app gives a display back in a way none of `sights` tells.
    func look() {
        guard isWatching else { return }
        looking?.cancel()
        looking = Task { [weak self] in
            for wait in Self.settling {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self, isWatching else { return }
                sayNext()
            }
        }
    }
}

extension Services {
    /// During a round, and until the offer of a break beside the camera is gone.
    var holdsAlerts: Bool {
        guard timer.options.holdsAlerts, timer.countdown.session?.isFocus == true else { return false }
        return timer.countdown.isRunning || timer.ended == .main
    }
}
