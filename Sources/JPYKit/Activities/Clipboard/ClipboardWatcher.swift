import AppKit

/// Notices new copies. macOS has no notification for this, so it compares one number twice a second.
@MainActor
final class ClipboardWatcher {
    private let pasteboard: NSPasteboard
    private let onCopy: (NSPasteboard, ClipboardSource) -> Void
    private var seen: Int
    private var timer: Timer?
    private var activation: (any NSObjectProtocol)?
    private var frontApp = ClipboardSource.unknown

    init(pasteboard: NSPasteboard, onCopy: @escaping (NSPasteboard, ClipboardSource) -> Void) {
        self.pasteboard = pasteboard
        self.onCopy = onCopy
        seen = pasteboard.changeCount
    }

    func start() {
        guard timer == nil else { return }
        frontApp = Self.source(NSWorkspace.shared.frontmostApplication)
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                // Credit a copy made just before switching to the app it came from.
                self?.check()
                self?.frontApp = Self.source(app)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        activation.map(NSWorkspace.shared.notificationCenter.removeObserver)
        activation = nil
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
