import CoreGraphics

/// What people can change about Windows. Every value needs a default.
struct WindowsOptions: Codable, Equatable {
    static let layoutLimit = 15
    static let gaps = 0...32

    /// Shown on the tile, in this order.
    var layouts = WindowAction.standard
    /// Points between snapped windows and around them.
    var gap = 0
    /// Off by default, because it takes over clicks while the keys are held.
    var dragsWindows = false
    var dragModifier = DragModifier.controlOption
    /// Empty until someone records one.
    var shortcuts: [WindowAction: HotKey] = [:]
    /// Pressing the same shortcut again goes from half to a third to two thirds.
    var cyclesSizes = true
}

enum DragModifier: String, Codable, CaseIterable, Identifiable {
    case controlOption, command, option, control

    var id: String { rawValue }

    var title: String {
        switch self {
        case .controlOption: "⌃⌥ Control Option"
        case .command: "⌘ Command"
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        }
    }

    var flags: CGEventFlags {
        switch self {
        case .controlOption: [.maskControl, .maskAlternate]
        case .command: .maskCommand
        case .option: .maskAlternate
        case .control: .maskControl
        }
    }
}

extension WindowsOptions {
    var hiddenLayouts: [WindowAction] { WindowAction.allCases.filter { !layouts.contains($0) } }

    mutating func show(_ action: WindowAction) {
        guard !layouts.contains(action), layouts.count < Self.layoutLimit else { return }
        layouts.append(action)
    }

    /// One always stays, so the tile has something to do.
    mutating func hide(_ action: WindowAction) {
        if layouts.count > 1 { layouts.removeAll { $0 == action } }
    }

    /// Few layouts get large buttons, many get three rows. No choice leaves a hole or a tiny target.
    var grid: [[WindowAction]] {
        // A saved list can be empty or too long when it was edited by hand.
        let shown = Array((layouts.isEmpty ? WindowAction.standard : layouts).prefix(Self.layoutLimit))
        let rows = shown.count <= 3 ? 1 : shown.count <= 10 ? 2 : 3
        let columns = (shown.count + rows - 1) / rows
        return stride(from: 0, to: shown.count, by: columns).map { Array(shown[$0..<min($0 + columns, shown.count)]) }
    }
}
