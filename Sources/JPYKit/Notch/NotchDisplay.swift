import AppKit

/// One display as the island sees it, in screen coordinates.
struct NotchDisplay: Equatable, Identifiable {
    var id: CGDirectDisplayID
    var frame: CGRect
    /// The strip the camera sits in. nil on a display without a notch, or at a resolution that leaves it out.
    var housing: CGRect?

    /// The island hangs from the camera, which is not always the exact middle. A whole point keeps edges sharp.
    var axis: CGFloat { (housing?.midX ?? frame.midX).rounded() }

    func metrics(_ values: PreferenceValues) -> NotchMetrics {
        let letters = values.appearanceOptions.letters
        guard let housing else { return NotchMetrics(notchWidth: 180, height: values.flatHeight, hasNotch: false, isFloating: values.appearanceOptions.outline == .floating, tucksAway: values.tucksAway, letters: letters) }
        // Even, so both sides end on a whole point, and a little wider than the camera so no gap shows.
        return NotchMetrics(notchWidth: ((housing.width + 1) / 2).rounded(.up) * 2, height: max(20, housing.height + values.notchHeightAdjustment), hasNotch: true, letters: letters)
    }
}

extension NotchDisplay {
    @MainActor init?(_ screen: NSScreen) {
        guard let number = screen.deviceDescription[.init("NSScreenNumber")] as? NSNumber else { return nil }
        self.init(id: number.uint32Value, frame: screen.frame)
        let height = screen.safeAreaInsets.top
        guard height > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, right.minX > left.maxX else { return }
        housing = CGRect(x: left.maxX, y: frame.maxY - height, width: right.minX - left.maxX, height: height)
    }

    /// The first one has the menu bar.
    @MainActor static func connected() -> [NotchDisplay] { NSScreen.screens.compactMap(NotchDisplay.init) }
}

extension [NotchDisplay] {
    func showing(_ choice: DisplayChoice) -> [NotchDisplay] {
        switch choice {
        case .main: Array(prefix(1))
        case .notch: [first { $0.housing != nil } ?? first].compactMap { $0 }
        // Mirrored displays can be listed twice in the same place.
        case .every: enumerated().filter { index, display in !prefix(index).contains { $0.frame == display.frame } }.map(\.element)
        }
    }

    /// The pointer stops exactly on the outer edges, which CGRect treats as outside.
    func under(_ point: CGPoint) -> NotchDisplay? {
        first { $0.frame.contains(point) } ?? first { $0.frame.insetBy(dx: -1, dy: -1).contains(point) }
    }
}
