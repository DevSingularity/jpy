import AppKit
import Observation

/// Holds back the keys, behind a protocol so a test never touches a real keyboard.
@MainActor
protocol KeyBlocking: AnyObject {
    /// The keys belong to no app, so macOS has to allow jpy for all of them.
    var isAllowed: Bool { get }
    /// While a password field has the keyboard, macOS shows its keys to nobody else, so they could not be held back.
    var isPasswordFieldActive: Bool { get }
    func askForAccess()
    /// Holds back every key until then, and lets go by itself, also when nobody calls `release`. False when macOS refuses.
    func block(until end: ContinuousClock.Instant, onEnd: @escaping @MainActor () -> Void) -> Bool
    func release()
}

/// Lets somebody wipe the keyboard. The mouse stays free, and it always ends: by its timer, by a click, when the Mac locks or sleeps, and with jpy itself.
@MainActor @Observable
final class KeyboardLock {
    enum Length: Int, CaseIterable, Identifiable {
        case half = 30, minute = 60, twoMinutes = 120

        var id: Self { self }
        var title: String { self == .half ? "30s" : "\(rawValue / 60)m" }
        var spoken: String { Duration.seconds(rawValue).formatted(.units(allowed: [.minutes, .seconds], width: .wide)) }
    }

    enum Trouble: Equatable { case needsAccess, passwordField, refused }

    /// nil while the keyboard is free.
    private(set) var secondsLeft: Int?
    /// Why the last try did not work, until somebody has read it.
    private(set) var trouble: Trouble?
    /// macOS never says that somebody refused, and asking again can show nothing.
    private(set) var hasAsked = false
    /// The keyboard is free again.
    @ObservationIgnored var ended: () -> Void = {}

    @ObservationIgnored private let keys: any KeyBlocking
    @ObservationIgnored private let endings: [(center: NotificationCenter, name: Notification.Name)]
    @ObservationIgnored private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    @ObservationIgnored private var countdown: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false

    /// Nobody is there to click any more, or jpy is on its way out.
    static let endings: [(center: NotificationCenter, name: Notification.Name)] = [
        NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
    ].map { (NSWorkspace.shared.notificationCenter, $0) } + [
        (DistributedNotificationCenter.default(), KeepAwake.locked), (.default, NSApplication.willTerminateNotification),
    ]

    init(keys: any KeyBlocking = KeyboardTap(), endings: [(center: NotificationCenter, name: Notification.Name)]? = nil) {
        (self.keys, self.endings) = (keys, endings ?? Self.endings)
    }

    var isLocked: Bool { secondsLeft != nil }
    /// "0:45"
    var timeLeft: String? { secondsLeft.map { Duration.seconds($0).formatted(.time(pattern: .minuteSecond)) } }

    func lock(for length: Length = .minute) { lock(for: .seconds(length.rawValue)) }

    /// Split out so a test does not wait for half a minute.
    func lock(for length: Duration) {
        guard !isDemo, !isLocked else { return }
        trouble = !keys.isAllowed ? .needsAccess : keys.isPasswordFieldActive ? .passwordField : nil
        guard trouble == nil else { return }
        let end = ContinuousClock.now + length
        // The ways out are there before the lock is.
        observers = endings.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.unlock() } })
        }
        guard keys.block(until: end, onEnd: { [weak self] in self?.unlock() }) else {
            forgetEndings()
            return trouble = .refused
        }
        count(to: end)
    }

    func unlock() {
        guard isLocked, !isDemo else { return }
        countdown?.cancel()
        keys.release()
        forgetEndings()
        secondsLeft = nil
        ended()
    }

    private func count(to end: ContinuousClock.Instant) {
        func left() -> Int { Int((ContinuousClock.now.duration(to: end) / .seconds(1)).rounded(.up)) }
        secondsLeft = max(1, left())
        countdown = Task { [weak self] in
            while !Task.isCancelled, let seconds = self?.secondsLeft {
                try? await Task.sleep(until: end - .seconds(seconds - 1), clock: .continuous)
                guard !Task.isCancelled else { return }
                guard left() > 0 else { return self?.unlock() ?? () }
                self?.secondsLeft = left()
            }
        }
    }

    private func forgetEndings() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers = []
    }

    // MARK: Permission

    func askForAccess() {
        guard !isDemo else { return }
        hasAsked = true
        keys.askForAccess()
    }

    func dismissTrouble() { trouble = nil }

    /// Somebody may have been to System Settings since.
    func look() { if trouble == .needsAccess, !isDemo, keys.isAllowed { trouble = nil } }

    // MARK: Demo

    func loadDemo() { isDemo = true }
    func showDemo(secondsLeft: Int? = nil, trouble: Trouble? = nil) { (self.secondsLeft, self.trouble) = (secondsLeft, trouble) }
}

extension Services {
    /// Comes before everything else beside the camera, on every display, because the button is the way out.
    var keyboardLockContent: ClosedContent? {
        guard let left = tools.keyboard.timeLeft, let seconds = tools.keyboard.secondsLeft else { return nil }
        let item = CompactItem(activity: .tools, symbol: "lock.fill", tint: Theme.orange, text: left, leading: "Keyboard locked", needsAttention: true,
                               spoken: "Keyboard locked, \(Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))) left")
        return ClosedContent(items: [item], offer: ClosedOffer(title: "Unlock", label: "Unlock the keyboard", tint: Theme.orange, width: 58) { [tools] in tools.keyboard.unlock() })
    }
}
