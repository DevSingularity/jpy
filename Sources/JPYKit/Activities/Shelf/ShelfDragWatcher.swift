import AppKit

/// Notices a drag of files or links starting in any app. Works only while the option is on.
@MainActor
final class ShelfDragWatcher {
    private let onDrag: (Bool) -> Void
    private var monitor: Any?
    private var seen = NSPasteboard(name: .drag).changeCount
    private var isDragging = false

    init(onDrag: @escaping (Bool) -> Void) { self.onDrag = onDrag }

    func start() {
        guard monitor == nil else { return }
        seen = NSPasteboard(name: .drag).changeCount
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let isUp = event.type == .leftMouseUp
            MainActor.assumeIsolated { isUp ? self?.ended() : self?.moved() }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        isDragging = false
    }

    private func moved() {
        guard !isDragging else { return }
        let pasteboard = NSPasteboard(name: .drag)
        // A drag of a window or a selection leaves this number alone.
        guard pasteboard.changeCount != seen else { return }
        seen = pasteboard.changeCount
        guard Self.isWanted(pasteboard.types ?? []) else { return }
        isDragging = true
        onDrag(true)
    }

    private func ended() {
        guard isDragging else { return }
        isDragging = false
        onDrag(false)
    }

    /// Plain text is left out: people drag it inside documents all day.
    static func isWanted(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains(.fileURL) || types.contains(.URL) || types.contains(where: PasteboardPromise.types.contains)
    }
}
