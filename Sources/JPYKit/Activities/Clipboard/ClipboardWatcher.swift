import AppKit

/// Notices new copies. macOS has no notification for this, so it compares one number once a second.
@MainActor
final class ClipboardWatcher {
    private let pasteboard: NSPasteboard
    private let onCopy: (NSPasteboard, ClipboardSource) -> Void
    private var seen: Int
    private var timer: Timer?
    private var observers: [any NSObjectProtocol] = []
    private var frontApp = ClipboardSource.unknown

    init(pasteboard: NSPasteboard, onCopy: @escaping (NSPasteboard, ClipboardSource) -> Void) {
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
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }

    func check() {
        let count = pasteboard.changeCount
        guard count != seen else { return }
        seen = count
        onCopy(pasteboard, frontApp)
    }

    private static func source(_ app: NSRunningApplication?) -> ClipboardSource {
        guard let app else { return .unknown }
        return ClipboardSource(bundleID: app.bundleIdentifier, name: app.localizedName ?? "Unknown app")
    }
}
