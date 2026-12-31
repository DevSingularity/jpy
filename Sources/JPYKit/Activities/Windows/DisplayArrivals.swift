import AppKit

/// Says once which displays were connected, after they stopped changing and nobody types or drags.
@MainActor
final class DisplayArrivals {
    struct Waits {
        var settling = SetupSwitcher.settling
        /// How long one has to be away before it counts as connected again. After sleep, some take many seconds to come back.
        var returning = SetupSwitcher.returning
        /// Without a key or a drag.
        var quiet = 2.0
        /// Later than this, moving windows would only be a surprise.
        var patience = Duration.seconds(120)
    }

    private let displays: () -> Set<String>
    private let sinceInput: () -> TimeInterval
    private let isLocked: () -> Bool
    private let news: [(center: NotificationCenter, name: Notification.Name)]
    private let waits: Waits
    private let onConnect: (Set<String>) -> Void
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var looking: Task<Void, Never>?
    private var known: Set<String> = []
    private var arrived: Set<String> = []

    static let unlocked = Notification.Name("com.apple.screenIsUnlocked")

    /// `news` is where macOS says that displays changed, and that the Mac was unlocked.
    init(displays: @escaping () -> Set<String>, sinceInput: @escaping () -> TimeInterval, isLocked: @escaping () -> Bool, news: (displays: NotificationCenter, lock: NotificationCenter),
         waits: Waits = Waits(), onConnect: @escaping (Set<String>) -> Void) {
        (self.displays, self.sinceInput, self.isLocked, self.waits, self.onConnect) = (displays, sinceInput, isLocked, waits, onConnect)
        self.news = [(news.displays, NSApplication.didChangeScreenParametersNotification), (news.lock, Self.unlocked)]
    }

    deinit {
        looking?.cancel()
        for (center, token) in observers { center.removeObserver(token) }
    }

    var isWatching: Bool { !observers.isEmpty }

    /// What is connected already did not just arrive.
    func start() {
        guard !isWatching else { return }
        known = displays()
        observers = news.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.look() } })
        }
    }

    func stop() {
        looking?.cancel()
        for (center, token) in observers { center.removeObserver(token) }
        (observers, looking, arrived) = ([], nil, [])
    }

    /// Every change starts the wait again. Time asleep does not count, or a display that wakes slowly would seem new.
    private func look() {
        looking?.cancel()
        looking = Task { [weak self, waits] in
            try? await Task.sleep(for: waits.settling, clock: .suspending)
            guard !Task.isCancelled, let now = self?.notice() else { return }
            // While the Mac is locked, macOS gives no app's windows away. Unlocking looks again.
            if self?.arrived.isEmpty == false, self?.isLocked() == false {
                let isQuiet = await self?.waitForQuiet() == true
                guard !Task.isCancelled, let self, !isLocked() else { return }
                let new = arrived.intersection(now)
                arrived = []
                if isQuiet, !new.isEmpty { onConnect(new) }
            }
            guard self?.known.isSubset(of: now) == false else { return }
            try? await Task.sleep(for: waits.returning, clock: .suspending)
            if !Task.isCancelled { self?.known = now }
        }
    }

    /// nil while no display is there at all, as in sleep.
    private func notice() -> Set<String>? {
        let now = displays()
        guard !now.isEmpty else { return nil }
        arrived.formUnion(now.subtracting(known))
        known.formUnion(now)
        return now
    }

    private func waitForQuiet() async -> Bool {
        let end = SuspendingClock.now + waits.patience
        while !Task.isCancelled, SuspendingClock.now < end {
            let since = sinceInput()
            if since >= waits.quiet { return true }
            try? await Task.sleep(for: .seconds(max(waits.quiet - since, 0.05)))
        }
        return false
    }

    nonisolated static func isMacLocked() -> Bool { (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true }

    /// macOS keeps these in shared memory, so asking needs no permission. A button held still sends nothing.
    nonisolated static func sinceKeyOrDrag() -> TimeInterval {
        if CGEventSource.buttonState(.combinedSessionState, button: .left) { return 0 }
        return [CGEventType.keyDown, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }
}

extension SceneDisplay {
    /// The first one has the menu bar.
    @MainActor static func connected() -> [SceneDisplay] {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? CGDirectDisplayID,
                  let id = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
            let area = DisplayArea(screen, mainHeight: height)
            return SceneDisplay(id: CFUUIDCreateString(nil, id) as String, name: UntrustedText.line(screen.localizedName, limit: 40) ?? "Display",
                                isBuiltIn: CGDisplayIsBuiltin(number) != 0, frame: area.frame, usable: area.usable)
        }
    }
}

extension DisplayArea {
    @MainActor init(_ screen: NSScreen, mainHeight: CGFloat) {
        self.init(frame: screen.frame, visible: screen.visibleFrame, safeTop: screen.safeAreaInsets.top, mainHeight: mainHeight)
    }
}
