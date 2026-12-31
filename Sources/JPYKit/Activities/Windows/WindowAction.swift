import Foundation

enum WindowAction: String, Codable, CodingKeyRepresentable, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, fill
    case topLeft, topRight, bottomLeft, bottomRight, centre
    case leftThird, centreThird, rightThird, nextDisplay, restore
    case leftTwoThirds, rightTwoThirds, sideBySide

    /// The tile before anyone changes it: five to a row, the ones used most first.
    static let standard: [WindowAction] = [
        .leftHalf, .rightHalf, .sideBySide, .fill, .centre,
        .topLeft, .topRight, .bottomLeft, .bottomRight, .restore,
        .topHalf, .bottomHalf, .leftThird, .rightThird, .nextDisplay,
    ]

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftHalf: "Left half"
        case .rightHalf: "Right half"
        case .topHalf: "Top half"
        case .bottomHalf: "Bottom half"
        case .fill: "Full"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .centre: "Centre"
        case .leftThird: "Left third"
        case .centreThird: "Centre third"
        case .rightThird: "Right third"
        case .nextDisplay: "Next display"
        case .restore: "Restore"
        case .leftTwoThirds: "Left two thirds"
        case .rightTwoThirds: "Right two thirds"
        case .sideBySide: "Side by side"
        }
    }

    /// Fits under a diagram.
    var shortTitle: String {
        switch self {
        case .leftTwoThirds: "Left 2/3"
        case .rightTwoThirds: "Right 2/3"
        default: title
        }
    }

    var summary: String {
        switch self {
        case .fill: "Fills the display, leaving the menu bar and Dock."
        case .centre: "Keeps its size and moves to the middle."
        case .nextDisplay: "Moves to your other display in the same place."
        case .restore: "Goes back to where it was before you snapped it."
        case .topLeft, .topRight, .bottomLeft, .bottomRight: "Snaps the front window to a quarter."
        case .leftThird, .centreThird, .rightThird: "Snaps the front window to a third."
        case .leftTwoThirds, .rightTwoThirds: "Snaps the front window to two thirds."
        case .sideBySide: "The front window goes left and the one behind it right. Again swaps them."
        default: "Snaps the front window to a half."
        }
    }

    var aliases: [String] {
        switch self {
        case .fill: ["Maximize", "Maximise", "Fill screen"]
        case .centre: ["Center window"]
        case .centreThird: ["Center third"]
        case .nextDisplay: ["Next monitor", "Move to next screen"]
        case .restore: ["Undo window", "Unsnap"]
        case .sideBySide: ["Split screen", "Split view", "Two windows"]
        case .topLeft, .topRight, .bottomLeft, .bottomRight: ["\(title) quarter"]
        default: []
        }
    }

    /// Position as fractions of the usable area, from the top left. nil when it depends on the window.
    var unitRect: CGRect? {
        let third = 1.0 / 3
        return switch self {
        case .leftHalf: CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .fill: CGRect(x: 0, y: 0, width: 1, height: 1)
        case .topLeft: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: CGRect(x: 0, y: 0, width: third, height: 1)
        case .centreThird: CGRect(x: third, y: 0, width: third, height: 1)
        case .rightThird: CGRect(x: third * 2, y: 0, width: third, height: 1)
        case .leftTwoThirds: CGRect(x: 0, y: 0, width: third * 2, height: 1)
        case .rightTwoThirds: CGRect(x: third, y: 0, width: third * 2, height: 1)
        case .centre, .nextDisplay, .restore, .sideBySide: nil
        }
    }

    /// The sizes a repeated shortcut goes through: half, a third, two thirds, always on the same edge.
    var cycle: [CGRect] {
        guard let unit = unitRect else { return [] }
        let sizes = [0.5, 1.0 / 3, 2.0 / 3]
        switch self {
        case .leftHalf, .rightHalf, .topLeft, .topRight, .bottomLeft, .bottomRight:
            return sizes.map { CGRect(x: unit.minX == 0 ? 0 : 1 - $0, y: unit.minY, width: $0, height: unit.height) }
        case .topHalf, .bottomHalf:
            return sizes.map { CGRect(x: 0, y: unit.minY == 0 ? 0 : 1 - $0, width: 1, height: $0) }
        default: return [unit]
        }
    }
}
