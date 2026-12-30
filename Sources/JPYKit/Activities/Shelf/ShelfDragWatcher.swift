import AppKit

/// When a drag of files or links from any app opens the shelf.
enum ShelfOpening: String, Codable, CaseIterable, Identifiable {
    case never, shaken, always

    var id: Self { self }

    var title: String {
        switch self {
        case .never: "Never"
        case .shaken: "When shaken"
        case .always: "Always"
        }
    }

    /// This was a switch once, and off was how it came. Only turning it on was a choice.
    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let wasOn = try? value.decode(Bool.self) {
            self = wasOn ? .always : .shaken
        } else if let opening = Self(rawValue: try value.decode(String.self)) {
            self = opening
        } else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Unknown choice")
        }
    }
}

enum ShelfDrag: Equatable {
    case started
    case shaken(at: CGPoint)
    /// Follows one of the others, once the button is up.
    case ended
}

/// Notices drags of files and links in other apps. Nothing reaches it while no button is down.
@MainActor
final class ShelfDragWatcher {
    let opening: ShelfOpening
    private let pasteboard: NSPasteboard
    private let onDrag: (ShelfDrag) -> Void
    private var monitor: Any?
    /// How the pasteboard was before this press. nil once this press has nothing more to tell.
    private var before: Int?
    private var shake: ShakeDetector?
    private var hasTold = false

    init(opening: ShelfOpening, pasteboard: NSPasteboard = NSPasteboard(name: .drag), onDrag: @escaping (ShelfDrag) -> Void) {
        self.opening = opening
        self.pasteboard = pasteboard
        self.onDrag = onDrag
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            // Events from other apps carry their place on the screen.
            let kind = event.type, point = event.locationInWindow, time = event.timestamp
            MainActor.assumeIsolated {
                switch kind {
                case .leftMouseDown: self?.pressed()
                case .leftMouseDragged: self?.moved(to: point, at: time)
                default: self?.released()
                }
            }
        }
    }

    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        released()
    }

    func pressed() {
        released()
        before = pasteboard.changeCount
    }

    func moved(to point: CGPoint, at time: TimeInterval) {
        if shake == nil {
            // Moving a window or selecting text leaves the pasteboard alone.
            guard let before, pasteboard.changeCount != before else { return }
            self.before = nil
            guard Self.isWanted(pasteboard.types ?? []) else { return }
            if opening == .always { return tell(.started) }
            shake = ShakeDetector()
        }
        if shake?.add(point, at: time) == true {
            shake = nil
            tell(.shaken(at: point))
        }
    }

    func released() {
        before = nil
        shake = nil
        guard hasTold else { return }
        hasTold = false
        onDrag(.ended)
    }

    private func tell(_ drag: ShelfDrag) {
        hasTold = true
        onDrag(drag)
    }

    /// Plain text is left out: people drag it inside documents all day.
    static func isWanted(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains(.fileURL) || types.contains(.URL) || types.contains(where: PasteboardPromise.types.contains)
    }
}
