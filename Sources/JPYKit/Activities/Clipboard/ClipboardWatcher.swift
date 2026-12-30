import AppKit

/// Notices new copies. macOS has no notification for this, so it compares one number, a few times a second while somebody types or clicks.
@MainActor
final class ClipboardWatcher {
    private let pasteboard: NSPasteboard
    /// Returns false when there was nothing to read yet.
    private let onCopy: (NSPasteboard, ClipboardSource) -> Bool
    private let quiet: () -> TimeInterval
    private var seen: Int
    private var timer: Timer?
    private var observers: [any NSObjectProtocol] = []
    private var frontApp = ClipboardSource.unknown
    private let isPasswordsOpen: @MainActor () -> Bool
    /// The window can be gone again by the time the copy is noticed.
    private var wasPasswordsOpen = false
    /// A copy whose content has not arrived, and the app that was in front when it was announced.
    private var pending: (since: Date, source: ClipboardSource, waited: Duration)?

    /// Two copies within one interval would leave only the second. By hand they need keys or clicks in between, and the first of
    /// those brings back the short interval. Without any, there is at most one copy, from a program or another device.
    nonisolated static func interval(quietFor seconds: TimeInterval) -> TimeInterval {
        switch seconds {
        case ..<3: 0.2
        case ..<60: 1
        default: 2
        }
    }

    /// Since the last key or click in any app. macOS keeps these in shared memory, so asking wakes nobody.
    nonisolated static func sinceKeyOrClick() -> TimeInterval {
        [CGEventType.keyDown, .leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }

    /// The number changes before the content is there: for a moment in any app, for seconds from another device.
    private static let patience: TimeInterval = 10
    /// Content from another device comes over the air while the main thread waits, because NSPasteboard is not safe on another.
    /// Once this much is spent on one copy, no further read starts. A read that has begun cannot be cut short.
    static let longestWait = Duration.milliseconds(500)

    init(pasteboard: NSPasteboard, quiet: @escaping () -> TimeInterval = ClipboardWatcher.sinceKeyOrClick, isPasswordsOpen: @escaping @MainActor () -> Bool = PasswordsMenu.isOpen,
         onCopy: @escaping (NSPasteboard, ClipboardSource) -> Bool) {
        self.pasteboard = pasteboard
        self.isPasswordsOpen = isPasswordsOpen
        self.quiet = quiet
        self.onCopy = onCopy
        seen = pasteboard.changeCount
    }

    func start() {
        guard observers.isEmpty else { return }
        frontApp = Self.source(NSWorkspace.shared.frontmostApplication)
        resume()
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated {
                    // Credit a copy made just before switching to the app it came from.
                    self?.check()
                    self?.frontApp = Self.source(app)
                    // In case the wake below never arrived.
                    self?.resume()
                }
            },
            // Nobody copies with the display off.
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause() }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resume() }
            },
        ]
    }

    func stop() {
        pause()
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    var isPolling: Bool { timer != nil }

    private func resume() {
        guard timer == nil else { return }
        // Moved on after each look, so its own interval never counts.
        let timer = Timer(timeInterval: 86_400, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.check()
                self?.planNext()
            }
        }
        self.timer = timer
        planNext()
        RunLoop.main.add(timer, forMode: .common)
    }

    private func planNext() {
        let wait = pending == nil ? Self.interval(quietFor: quiet()) : Self.interval(quietFor: 0)
        timer?.fireDate = Date(timeIntervalSinceNow: wait)
        // Lets macOS wake once for several apps.
        timer?.tolerance = wait / 4
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }

    func check() {
        let count = pasteboard.changeCount, isPasswordsOpen = isPasswordsOpen()
        if count != seen {
            seen = count
            pending = (.now, isPasswordsOpen || wasPasswordsOpen ? PasswordsMenu.source : frontApp, .zero)
        }
        wasPasswordsOpen = isPasswordsOpen
        guard let pending else { return }
        var isRead = false
        let waited = pending.waited + ContinuousClock().measure { isRead = onCopy(pasteboard, pending.source) }
        let isOver = waited > Self.longestWait || Date.now.timeIntervalSince(pending.since) > Self.patience
        self.pending = isRead || isOver ? nil : (pending.since, pending.source, waited)
    }

    private static func source(_ app: NSRunningApplication?) -> ClipboardSource {
        guard let app else { return .unknown }
        if app.bundleIdentifier == PasswordsMenu.helper { return PasswordsMenu.source }
        return ClipboardSource(bundleID: app.bundleIdentifier, name: app.localizedName ?? "Unknown app")
    }
}
