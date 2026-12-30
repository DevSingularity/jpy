import AppKit

/// Tells a file on its way to the notch from a window, a selection or a link that passes it.
struct LandingJudge {
    private var seen: Int
    private var hasMoved = false

    init(seen: Int) { self.seen = seen }

    /// The pasteboard is read only near the notch.
    func isFile(count: Int, types: () -> [NSPasteboard.PasteboardType]) -> Bool {
        // A drag of a window or a selection leaves the number alone, and the last file is still on the pasteboard.
        guard count != seen else { return false }
        // Links are left out: people drag tabs and bookmarks along the top of the screen.
        let types = types()
        return types.contains(.fileURL) || types.contains(where: PasteboardPromise.types.contains)
    }

    mutating func moved() { hasMoved = true }

    /// Clicks end nothing, so they cost nothing.
    mutating func ended(count: () -> Int) {
        if hasMoved { seen = count() }
        hasMoved = false
    }
}

/// Follows drags in other apps. macOS sends nothing while no button is held.
@MainActor
final class LandingWatch {
    private var judge = LandingJudge(seen: NSPasteboard(name: .drag).changeCount)
    private var monitor: Any?

    /// `isNear` comes first, because it costs nothing.
    init(isNear: @escaping @MainActor () -> Bool, onChange: @escaping @MainActor (Bool) -> Void) {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let isUp = event.type == .leftMouseUp
            MainActor.assumeIsolated {
                guard let self else { return }
                let pasteboard = NSPasteboard(name: .drag)
                if isUp {
                    self.judge.ended { pasteboard.changeCount }
                    onChange(false)
                } else {
                    self.judge.moved()
                    onChange(isNear() && self.judge.isFile(count: pasteboard.changeCount) { pasteboard.types ?? [] })
                }
            }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
    }
}
