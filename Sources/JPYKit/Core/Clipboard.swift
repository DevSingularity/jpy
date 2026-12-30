import AppKit

/// The only way to the Mac's clipboard, so every write lets the history look first.
@MainActor
enum Clipboard {
    /// Turned on by the app at launch. Tests leave it off, so none of them can replace what somebody copied.
    nonisolated(unsafe) static var isLive = false

    /// Takes in what a write is about to replace. Set by the history while it runs, per pasteboard.
    static var beforeWrite: [NSPasteboard.Name: () -> Void] = [:]

    nonisolated static var general: NSPasteboard {
        precondition(isLive, "This would use the real clipboard. Pass NSPasteboard.withUniqueName() instead.")
        return .general
    }

    /// `isOwn` keeps the write itself out of the history.
    @discardableResult
    static func write<Result>(to pasteboard: NSPasteboard = general, isOwn: Bool = false, _ content: (NSPasteboard) -> Result) -> Result {
        beforeWrite[pasteboard.name]?()
        pasteboard.clearContents()
        let result = content(pasteboard)
        if isOwn {
            pasteboard.addTypes([Paster.ownType], owner: nil)
            pasteboard.setData(Data(), forType: Paster.ownType)
        }
        return result
    }
}
