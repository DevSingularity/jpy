import Foundation

/// A kind of result in Search.
enum QuickKind: String, Codable, CaseIterable, Identifiable {
    case answers, apps, commands, agenda, notes, files, pictures, links, snippets, scripts, shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .answers: "Answers"
        case .apps: "Apps"
        case .commands: "Commands"
        case .agenda: "Events and tasks"
        case .notes: "Notes"
        case .files: "Files"
        case .pictures: "Copied images"
        case .links: "Links"
        case .snippets: "Snippets"
        case .scripts: "Scripts"
        case .shortcuts: "Apple Shortcuts"
        }
    }

    var summary: String {
        switch self {
        case .answers: if #available(macOS 15, *) { "Sums, units, currencies, times, dates, and words after define, translate or qr" } else { "Sums, units, currencies, times, dates, and words after define or qr" }
        case .apps: "Everything in your Applications folders"
        case .commands: "Windows, components, timer 10, task call Sam"
        case .agenda: "Calendar for today and tomorrow, and tasks due today"
        case .notes: "By the words in them"
        case .files: "By name, from your home folder"
        case .pictures: "By the words in them, from your clipboard history"
        case .links: "Web searches and addresses you saved below"
        case .snippets: "Text you saved below"
        case .scripts: "From the folders you add below"
        case .shortcuts: "By name, from the Shortcuts app"
        }
    }

    var symbol: String {
        switch self {
        case .answers: "equal"
        case .apps: "square.grid.2x2"
        case .commands: "command"
        case .agenda: "calendar"
        case .notes: "note.text"
        case .files: "doc"
        case .pictures: "photo"
        case .links: "link"
        case .snippets: "text.quote"
        case .scripts: "terminal"
        case .shortcuts: AppleShortcut.symbol
        }
    }
}

/// What people can change about Search. Every value needs a default.
struct QuickOptions: Codable, Equatable {
    /// Also the order of the groups when `keepsOrder` is on.
    var order = QuickKind.allCases
    var hidden: Set<QuickKind> = []
    /// Off puts the group with the best match first.
    var keepsOrder = false
    /// Before typing. Off keeps habits private while sharing a screen.
    var showsRecent = true
    /// A date or an address copied just now gets a row of its own.
    var offersCopied = true
    /// Nothing is looked for until somebody adds one.
    var scriptFolders: [String] = []
    /// A language of macOS, such as "de". nil is the other language of this Mac.
    var translatesInto: String?

    var shown: [QuickKind] { order.filter { !hidden.contains($0) } }

    mutating func setShown(_ kind: QuickKind, _ shows: Bool) {
        if shows { hidden.remove(kind) } else if shown.count > 1 { hidden.insert(kind) }
    }
}

extension QuickOptions {
    /// Reads options saved by an older or newer version. Kinds it does not mention go last.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func kinds(_ key: CodingKeys) -> [QuickKind] {
            ((try? values.decode([String].self, forKey: key)) ?? []).compactMap(QuickKind.init)
        }
        let saved = kinds(.order).reduce(into: [QuickKind]()) { if !$0.contains($1) { $0.append($1) } }
        order = saved + QuickKind.allCases.filter { !saved.contains($0) }
        hidden = Set(kinds(.hidden))
        if hidden.count == QuickKind.allCases.count { hidden = [] }
        keepsOrder = (try? values.decode(Bool.self, forKey: .keepsOrder)) ?? false
        offersCopied = (try? values.decode(Bool.self, forKey: .offersCopied)) ?? true
        scriptFolders = (try? values.decode([String].self, forKey: .scriptFolders)) ?? []
        translatesInto = try? values.decode(String.self, forKey: .translatesInto)
        showsRecent = (try? values.decode(Bool.self, forKey: .showsRecent)) ?? true
    }
}
