import AppKit

/// Notices new copies. macOS has no notification for this, so it compares one number a few times a second.
@MainActor
final class ClipboardWatcher {
    private let pasteboard: NSPasteboard
    /// Returns false when there was nothing to read yet.
    private let onCopy: (NSPasteboard, ClipboardSource) -> Bool
    private var seen: Int
    private var timer: Timer?
    private var observers: [any NSObjectProtocol] = []
    private var frontApp = ClipboardSource.unknown
    /// A copy whose content has not arrived, and the app that was in front when it was announced.
    private var pending: (since: Date, source: ClipboardSource, waited: Duration)?

    /// Two copies within one interval would leave only the second.
    private static let interval = 0.2
    /// The number changes before the content is there: for a moment in any app, for seconds from another device.
    private static let patience: TimeInterval = 10
    /// Content from another device comes over the air while the main thread waits, because NSPasteboard is not safe on another.
    /// Once this much is spent on one copy, no further read starts. A read that has begun cannot be cut short.
    static let longestWait = Duration.milliseconds(500)

    init(pasteboard: NSPasteboard, onCopy: @escaping (NSPasteboard, ClipboardSource) -> Bool) {
        self.pasteboard = pasteboard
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
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }

    func check() {
        let count = pasteboard.changeCount
        if count != seen {
            seen = count
            pending = (.now, frontApp, .zero)
        }
        guard let pending else { return }
        var isRead = false
        let waited = pending.waited + ContinuousClock().measure { isRead = onCopy(pasteboard, pending.source) }
        let isOver = waited > Self.longestWait || Date.now.timeIntervalSince(pending.since) > Self.patience
        self.pending = isRead || isOver ? nil : (pending.since, pending.source, waited)
    }

    private static func source(_ app: NSRunningApplication?) -> ClipboardSource {
        guard let app else { return .unknown }
        return ClipboardSource(bundleID: app.bundleIdentifier, name: app.localizedName ?? "Unknown app")
    }
}
