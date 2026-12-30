import AppKit

/// How far back a delete reaches.
enum ClipboardSpan: CaseIterable, Equatable {
    case fiveMinutes, quarter, hour, today

    var title: String {
        switch self {
        case .fiveMinutes: "Delete the last 5 minutes"
        case .quarter: "Delete the last 15 minutes"
        case .hour: "Delete the last hour"
        case .today: "Delete everything from today"
        }
    }

    func start(before now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .fiveMinutes: now.addingTimeInterval(-5 * 60)
        case .quarter: now.addingTimeInterval(-15 * 60)
        case .hour: now.addingTimeInterval(-60 * 60)
        case .today: calendar.startOfDay(for: now)
        }
    }
}

enum ClipboardCommand: Equatable {
    /// Command D: this one too, wherever the others are.
    case mark
    case move(Int), extend(Int), pick(Int), filter(Int), escape, actions, undo
    /// Return, Command Return and Shift Return.
    case use, useOther, usePlain
    case copy, copyPlain, copyCode, open
    /// Shows the other ways to paste it.
    case forms
    case edit, name, snippet, savePicture, pin, group, delete, deleteRecent(ClipboardSpan)

    /// The top-row digits, which sit in the same place on every layout.
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    /// Return and Enter.
    static let returns: Set<UInt16> = [36, 76]

    init?(shortcut characters: String?, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        guard modifiers.intersection([.command, .shift, .option, .control]) == .command else { return nil }
        if let index = Self.digits.firstIndex(of: keyCode) {
            self = .pick(index)
        } else if Self.returns.contains(keyCode) {
            self = .useOther
        } else if keyCode == 51 {
            self = .delete
        } else {
            switch characters?.lowercased() {
            case "c": self = .copy
            case "d": self = .mark
            case "e": self = .edit
            case "g": self = .group
            case "j": self = .forms
            case "k": self = .actions
            case "n": self = .name
            case "o": self = .open
            case "p": self = .pin
            case "s": self = .snippet
            case "t": self = .copyPlain
            case "z": self = .undo
            default: return nil
            }
        }
    }

    /// Text system commands, so an input method finishes composing before Return or the arrows act on the list.
    init?(selector: Selector, isShiftDown: Bool) {
        switch selector {
        case #selector(NSResponder.moveUp(_:)): self = .move(-1)
        case #selector(NSResponder.moveDown(_:)): self = .move(1)
        case #selector(NSResponder.moveUpAndModifySelection(_:)): self = .extend(-1)
        case #selector(NSResponder.moveDownAndModifySelection(_:)): self = .extend(1)
        case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): self = .move(-6)
        case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): self = .move(6)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)): self = isShiftDown ? .usePlain : .use
        case #selector(NSResponder.insertTab(_:)): self = .filter(1)
        case #selector(NSResponder.insertBacktab(_:)): self = .filter(-1)
        case #selector(NSResponder.cancelOperation(_:)): self = .escape
        default: return nil
        }
    }
}
