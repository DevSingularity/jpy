import Foundation

/// A shorter way to one result of Search: a word to type, keys to press in any app, or both.
struct QuickHandle: Codable, Equatable, Identifiable {
    /// The identifier of the result.
    let id: String
    /// Kept, so Settings can name an app that is gone.
    var name: String
    var keyword = ""
    var shortcut: HotKey?

    var isEmpty: Bool { keyword.isEmpty && shortcut == nil }
}

extension [QuickHandle] {
    subscript(id: String) -> QuickHandle? { first { $0.id == id } }

    /// One without a word and without keys is not kept.
    mutating func change(_ id: String, name: String, _ change: (inout QuickHandle) -> Void) {
        var handle = self[id] ?? QuickHandle(id: id, name: name)
        change(&handle)
        if let place = firstIndex(where: { $0.id == id }) {
            if handle.isEmpty { remove(at: place) } else { self[place] = handle }
        } else if !handle.isEmpty { append(handle) }
    }
}

extension QuickItem {
    /// What will not be there next time cannot have one.
    var takesKeyword: Bool { if case .emoji = content { false } else { isRemembered && !isMaps } }

    /// Shortcuts that have a place of their own stay there, so there is one for each thing.
    var shortcutAction: HotKeyCenter.Action? {
        guard isRemembered, !isMaps else { return nil }
        return switch content {
        case .command(.clipboard): .clipboard
        case .command(.window(let action)): .window(action)
        case .command(.act(let action)): .act(action)
        case .command(.open(let activity, _)): .component(activity)
        case .emoji: nil
        default: .result(id)
        }
    }

    /// Made for one copied address, not one of the links people keep.
    private var isMaps: Bool { if case .link(.maps, _) = content { true } else { false } }

    /// The result a shortcut was recorded for, also while its app or file is not in any list.
    init?(handle: QuickHandle) {
        if handle.id.hasPrefix(Self.appPrefix) {
            self.init(content: .app(AppEntry(name: handle.name, path: String(handle.id.dropFirst(Self.appPrefix.count)))))
        } else if handle.id.hasPrefix(Self.filePrefix) {
            self.init(content: .file(FileEntry(path: String(handle.id.dropFirst(Self.filePrefix.count)))))
        } else if handle.id.hasPrefix(Self.scriptPrefix), let script = SearchScript(file: String(handle.id.dropFirst(Self.scriptPrefix.count))) {
            self.init(content: .script(script))
        } else if handle.id.hasPrefix(Self.shortcutPrefix), case let id = String(handle.id.dropFirst(Self.shortcutPrefix.count)), AppleShortcut.isID(id) {
            self.init(content: .shortcut(AppleShortcut(id: id, name: handle.name)))
        } else { return nil }
    }
}
