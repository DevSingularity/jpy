import AppKit

struct ScreenWindow: Equatable {
    var id: CGWindowID
    var pid: pid_t
    var frame: CGRect
}

/// Which displays a film, a presentation or a fullscreen app fills.
struct FullscreenJudge {
    private(set) var filled: [CGDirectDisplayID: CGWindowID] = [:]

    /// A maximised window can be just as large. Only the app in front says whether it hid the menu bar,
    /// so a display counts from then on until that window is gone, also after a click on another display.
    mutating func update(displays: [NotchDisplay], windows: [ScreenWindow], front: pid_t?, frontHidesMenuBar: Bool) {
        filled = displays.reduce(into: [:]) { result, display in
            let filling = windows.filter { Self.fills($0.frame, display) }
            let own = filling.first { $0.pid == front }, before = filling.first { $0.id == filled[display.id] && $0.pid != front }
            result[display.id] = (frontHidesMenuBar ? own : nil)?.id ?? before?.id
        }
    }

    /// From the bottom up to the camera. Split View shares the width between two windows.
    static func fills(_ window: CGRect, _ display: NotchDisplay) -> Bool {
        let top = display.housing?.minY ?? display.frame.maxY
        return window.minY <= display.frame.minY + 0.5 && window.maxY >= top - 0.5
            && window.intersection(display.frame).width > display.frame.width / 5
    }
}

/// Looks only when an app or Space changes, never on a timer.
@MainActor
final class FullscreenWatch {
    private(set) var judge = FullscreenJudge()
    private let displays: @MainActor () -> [NotchDisplay]
    private let onChange: () -> Void
    private var observers: [NSObjectProtocol] = []
    private var options: NSKeyValueObservation?
    private var looking: Task<Void, Never>?

    init(displays: @escaping @MainActor () -> [NotchDisplay], onChange: @escaping () -> Void) {
        self.displays = displays
        self.onChange = onChange
        observers = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification].map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
        }
        options = NSApplication.shared.observe(\.currentSystemPresentationOptions) { [weak self] _, _ in
            Task { @MainActor in self?.look() }
        }
        look()
    }

    func stop() {
        looking?.cancel()
        options = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }

    /// Looks again while the window grows into place or shrinks back.
    func look() {
        looking?.cancel()
        looking = Task { [weak self] in
            for wait in [0, 0.4, 0.8] {
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled, let self else { return }
                lookOnce()
            }
        }
    }

    private func lookOnce() {
        let hidesMenuBar = !NSApp.currentSystemPresentationOptions.isDisjoint(with: [.fullScreen, .hideMenuBar, .autoHideMenuBar])
        guard hidesMenuBar || !judge.filled.isEmpty else { return }
        let before = judge.filled
        judge.update(displays: displays(), windows: Self.windows(), front: NSWorkspace.shared.frontmostApplication?.processIdentifier, frontHidesMenuBar: hidesMenuBar)
        if judge.filled != before { onChange() }
    }

    /// Places and owners only, which needs no permission.
    private static func windows() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber] as? CGWindowID, let pid = info[kCGWindowOwnerPID] as? pid_t, pid != getpid(),
                  let layer = info[kCGWindowLayer] as? Int, layer >= 0, (info[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            // Quartz counts down from the top of the main display.
            return ScreenWindow(id: id, pid: pid, frame: CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height))
        }
    }
}
