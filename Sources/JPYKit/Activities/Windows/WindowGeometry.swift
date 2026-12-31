import Foundation

/// One display. `usable` leaves out the menu bar, the notch and the Dock.
/// Everything here is measured from the top left of the main display, y down, as Accessibility does.
struct DisplayArea: Equatable, Sendable {
    var frame: CGRect
    var usable: CGRect
}

extension DisplayArea {
    /// From AppKit rects, whose y grows upwards from the bottom of the main display.
    init(frame: CGRect, visible: CGRect, safeTop: CGFloat, mainHeight: CGFloat) {
        func flip(_ rect: CGRect) -> CGRect { CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height) }
        self.frame = flip(frame)
        var usable = flip(visible)
        // With a hidden menu bar the visible area can run behind the camera.
        let top = max(usable.minY, self.frame.minY + safeTop)
        usable.size.height = usable.maxY - top
        usable.origin.y = top
        self.usable = usable
    }
}

enum WindowGeometry {
    static let tolerance: CGFloat = 12

    /// `cycles` picks the next size when the window already has one of the action's sizes.
    static func frame(for action: WindowAction, window: CGRect, on display: DisplayArea, gap: CGFloat = 0, cycles: Bool = false) -> CGRect? {
        if let unit = action.unitRect {
            guard cycles else { return place(unit, in: display.usable, gap: gap) }
            let frames = action.cycle.map { place($0, in: display.usable, gap: gap) }
            return frames[((frames.firstIndex { isClose(window, $0) } ?? -1) + 1) % frames.count]
        }
        guard action == .centre else { return nil }
        let size = fitted(window.size, in: display.usable)
        return CGRect(x: (display.usable.midX - size.width / 2).rounded(), y: (display.usable.midY - size.height / 2).rounded(),
                      width: size.width, height: size.height)
    }

    /// Rounds edges, not sizes, so neighbours meet without a gap or overlap.
    /// Half the gap goes around the area and half around each window, so every space is the same.
    static func place(_ unit: CGRect, in area: CGRect, gap: CGFloat = 0) -> CGRect {
        let area = area.insetBy(dx: gap / 2, dy: gap / 2)
        let left = (area.minX + area.width * unit.minX).rounded(), right = (area.minX + area.width * unit.maxX).rounded()
        let top = (area.minY + area.height * unit.minY).rounded(), bottom = (area.minY + area.height * unit.maxY).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top).insetBy(dx: gap / 2, dy: gap / 2)
    }

    private static func fitted(_ size: CGSize, in area: CGRect) -> CGSize {
        CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
    }

    /// The display holding most of the window, or the closest one when it is off every display.
    static func display(for window: CGRect, in displays: [DisplayArea]) -> Int? {
        func overlap(_ index: Int) -> CGFloat {
            let shared = displays[index].frame.intersection(window)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        func distance(_ index: Int) -> CGFloat {
            hypot(displays[index].frame.midX - window.midX, displays[index].frame.midY - window.midY)
        }
        guard let best = displays.indices.max(by: { overlap($0) < overlap($1) }) else { return nil }
        return overlap(best) > 0 ? best : displays.indices.min { distance($0) < distance($1) }
    }

    /// Left to right, then top to bottom, and round again.
    static func nextDisplay(after index: Int, in displays: [DisplayArea]) -> Int? {
        guard displays.count > 1 else { return nil }
        let order = displays.indices.sorted {
            (displays[$0].frame.minX, displays[$0].frame.minY) < (displays[$1].frame.minX, displays[$1].frame.minY)
        }
        return order.firstIndex(of: index).map { order[($0 + 1) % order.count] }
    }

    /// A snapped window stays snapped. Any other keeps its size and its place relative to the free space.
    static func move(_ window: CGRect, from source: DisplayArea, to target: DisplayArea, gap: CGFloat = 0) -> CGRect {
        if let layout = layout(of: window, on: source, gap: gap), let unit = layout.unitRect { return place(unit, in: target.usable, gap: gap) }
        let size = fitted(window.size, in: target.usable)
        func position(_ offset: CGFloat, _ free: CGFloat, _ newFree: CGFloat) -> CGFloat {
            newFree * (free > 0 ? min(max(offset / free, 0), 1) : 0.5)
        }
        let x = position(window.minX - source.usable.minX, source.usable.width - window.width, target.usable.width - size.width)
        let y = position(window.minY - source.usable.minY, source.usable.height - window.height, target.usable.height - size.height)
        return CGRect(x: (target.usable.minX + x).rounded(), y: (target.usable.minY + y).rounded(), width: size.width, height: size.height)
    }

    /// As it is, or moved and made smaller until all of it is in sight.
    static func inside(_ window: CGRect, _ area: CGRect) -> CGRect {
        let size = fitted(window.size, in: area)
        return CGRect(x: min(max(window.minX, area.minX), area.maxX - size.width), y: min(max(window.minY, area.minY), area.maxY - size.height),
                      width: size.width, height: size.height)
    }

    /// Which layout a window already has. Terminals snap to whole characters, hence the tolerance.
    static func layout(of window: CGRect, on display: DisplayArea, gap: CGFloat = 0) -> WindowAction? {
        WindowAction.allCases.first { action in
            guard let unit = action.unitRect else { return false }
            return isClose(window, place(unit, in: display.usable, gap: gap))
        }
    }

    /// The front window goes left. When the two already stand like that, they swap.
    static func sides(front: CGRect, other: CGRect, on display: DisplayArea, gap: CGFloat = 0) -> (front: WindowAction, other: WindowAction) {
        let inside = display.usable.insetBy(dx: gap, dy: gap)
        /// Also for one that keeps its own size, as System Settings does.
        func stands(_ window: CGRect, _ side: WindowAction) -> Bool {
            guard let unit = side.unitRect else { return false }
            let spot = CGRect(origin: origin(for: window.size, wanted: place(unit, in: display.usable, gap: gap), in: inside), size: window.size)
            return layout(of: window, on: display, gap: gap) == side || isClose(window, spot, tolerance: 2)
        }
        let middle = display.usable.midX
        let isPaired = front.midX < middle && other.midX > middle && stands(front, .leftHalf) && stands(other, .rightHalf)
        return isPaired ? (.rightHalf, .leftHalf) : (.leftHalf, .rightHalf)
    }

    static func isClose(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = tolerance) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.maxX - b.maxX) <= tolerance && abs(a.maxY - b.maxY) <= tolerance
    }

    /// Nothing moved and there was somewhere to go. A window that keeps its own size can already be in place.
    static func isRefused(_ target: CGRect, before: CGRect, after: CGRect, usable: CGRect?) -> Bool {
        guard isClose(after, before, tolerance: 1), !isClose(target, before, tolerance: 1) else { return false }
        guard let usable else { return true }
        return !isClose(CGRect(origin: origin(for: after.size, wanted: target, in: usable), size: after.size), after, tolerance: 1)
    }

    /// Some windows refuse to shrink. Keep the edge that was asked for, then keep it on the display.
    static func origin(for actual: CGSize, wanted: CGRect, in usable: CGRect) -> CGPoint {
        func align(_ low: CGFloat, _ high: CGFloat, _ length: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let isAtStart = abs(low - start) < 1, isAtEnd = abs(high - end) < 1
            let position = isAtStart ? low : isAtEnd ? high - length : (low + high - length) / 2
            return max(start, min(position, end - length)).rounded()
        }
        return CGPoint(x: align(wanted.minX, wanted.maxX, actual.width, usable.minX, usable.maxX),
                       y: align(wanted.minY, wanted.maxY, actual.height, usable.minY, usable.maxY))
    }
}

/// Where windows were before they were snapped.
struct RestoreMemory<Key: Hashable> {
    private var entries: [Key: (original: CGRect, snapped: CGRect)] = [:]
    private var order: [Key] = []
    static var limit: Int { 50 }

    /// Snapping twice keeps the first frame. Moving a window by hand in between starts over.
    mutating func snapped(_ key: Key, from before: CGRect, to after: CGRect) {
        var original = before
        if let entry = entries[key], WindowGeometry.isClose(entry.snapped, before, tolerance: 2) { original = entry.original }
        entries[key] = (original, after)
        order.removeAll { $0 == key }
        order.append(key)
        if order.count > Self.limit { entries[order.removeFirst()] = nil }
    }

    func original(_ key: Key) -> CGRect? { entries[key]?.original }

    mutating func forget(_ key: Key) {
        entries[key] = nil
        order.removeAll { $0 == key }
    }
}
