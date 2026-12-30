import Foundation

/// Where one component's window was left. Saved on this Mac.
struct WindowPlace: Codable, Equatable {
    /// Top left, so a window that grows keeps its header in place. nil until it was dragged.
    var corner: CGPoint?
    var isPinned: Bool
}

/// Kept apart from the preferences, which many parts of jpy watch.
struct WindowPlaces {
    static let key = "windowPlaces"

    /// nil keeps everything in memory.
    let defaults: UserDefaults?
    private var saved: [String: WindowPlace]

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        saved = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: WindowPlace].self, from: $0) } ?? [:]
    }

    subscript(activity: ActivityID) -> WindowPlace {
        get { saved[activity.rawValue] ?? WindowPlace(isPinned: activity.startsPinned) }
        set {
            saved[activity.rawValue] = newValue
            if let defaults, let data = try? JSONEncoder().encode(saved) { defaults.set(data, forKey: Self.key) }
        }
    }
}

/// Pure placement. Areas are what the menu bar and the Dock leave of each display.
enum WindowPlacement {
    private static let step: CGFloat = 28

    /// The saved spot, moved fully into its display. Without one, or when its display is gone, the first spot on the main display.
    static func frame(size: CGSize, corner: CGPoint?, startsAtTop: Bool, areas: [CGRect], main: CGRect, taken: [CGPoint] = []) -> CGRect {
        if let corner {
            let wanted = CGRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
            if let area = areas.max(by: { overlap($0, wanted) < overlap($1, wanted) }), overlap(area, wanted) > 0 { return fit(wanted, in: area) }
        }
        var top = CGPoint(x: (main.midX - size.width / 2).rounded(), y: startsAtTop ? main.maxY : (main.maxY - main.height * 0.2).rounded())
        while taken.contains(top) { top = CGPoint(x: top.x + step, y: top.y - step) }
        return fit(CGRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height), in: main)
    }

    /// Next to a drag, never under it, so letting go still lands where the pointer was. The first side with room wins.
    static func frame(size: CGSize, beside pointer: CGPoint, areas: [CGRect], main: CGRect) -> CGRect {
        let area = areas.first { $0.insetBy(dx: -1, dy: -1).contains(pointer) } ?? main
        let gap: CGFloat = 32, across = pointer.y - size.height / 2, along = pointer.x - size.width / 2
        let sides = [CGPoint(x: pointer.x + gap, y: across), CGPoint(x: pointer.x - gap - size.width, y: across),
                     CGPoint(x: along, y: pointer.y - gap - size.height), CGPoint(x: along, y: pointer.y + gap)]
            .map { fit(CGRect(origin: CGPoint(x: $0.x.rounded(), y: $0.y.rounded()), size: size), in: area) }
        return sides.first { !$0.insetBy(dx: 1 - gap, dy: 1 - gap).contains(pointer) } ?? sides[0]
    }

    private static func overlap(_ area: CGRect, _ frame: CGRect) -> CGFloat {
        let shared = area.intersection(frame)
        return shared.isNull ? 0 : shared.width * shared.height
    }

    /// The top left wins on a display that is too small, since that is where the header is.
    private static func fit(_ frame: CGRect, in area: CGRect) -> CGRect {
        var frame = frame
        frame.origin.x = max(min(frame.minX, area.maxX - frame.width), area.minX)
        frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
        return frame
    }
}
