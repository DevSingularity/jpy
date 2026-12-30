import Foundation

/// A name for pinned copies that belong together, such as "Work" or "Replies".
struct ClipboardGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String

    var title: String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Unnamed" : name
    }
}

/// What people can change about Clipboard. Every value needs a default.
struct ClipboardOptions: Codable, Equatable {
    enum Rows: String, Codable { case comfortable, compact }
    enum Shows: String, Codable { case recent, pinned }
    /// Due after the first copy that had to be pasted by hand, settled by any answer.
    enum PasteOffer: String, Codable { case waiting, due, settled }

    var keepsHistory = true
    /// How many copies to keep, not counting pinned ones. 0 keeps them all.
    var limit = 0
    var pastesPlain = false
    var rows = Rows.comfortable
    var playsSound = false
    var groups: [ClipboardGroup] = []
    var tile = Shows.recent
    /// Copies you use again go back to the top.
    var movesUsed = false
    /// Pastes one copy after another. Off until one is recorded.
    var pasteNextShortcut: HotKey?
    var pasteOffer = PasteOffer.waiting

    /// Pictures and files have no plain version people expect, so only text follows the setting.
    func isPlain(_ kind: ClipboardItem.Kind, isShiftDown: Bool = false) -> Bool {
        kind == .image || kind == .file ? isShiftDown : pastesPlain != isShiftDown
    }
}

struct ClipboardSection: Equatable {
    var id: String
    var title: String
    var items: [ClipboardItem]

    /// Named groups in the order people gave them, then pins without a group.
    static func pinned(_ items: [ClipboardItem], groups: [ClipboardGroup]) -> [ClipboardSection] {
        let known = Set(groups.map(\.id))
        let sorted = Dictionary(grouping: items.filter(\.isPinned)) { $0.group.flatMap { known.contains($0) ? $0 : nil } }
        let named = groups.map { ClipboardSection(id: $0.id.uuidString, title: $0.title, items: sorted[$0.id] ?? []) }
        return (named + [ClipboardSection(id: "pinned", title: "Pinned", items: sorted[nil] ?? [])]).filter { !$0.items.isEmpty }
    }
}
