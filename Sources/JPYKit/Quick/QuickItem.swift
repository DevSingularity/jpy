import Foundation

/// What Search asks the rest of jpy to do.
enum QuickCommand: Hashable {
    case open(ActivityID), clipboard, settings, library, lockScreen, window(WindowAction), capture(CaptureAction)

    static let all: [QuickCommand] = [.clipboard, .settings, .library, .lockScreen]
        + ActivityID.allCases.map(QuickCommand.open)
        + WindowAction.allCases.map(QuickCommand.window)
        + CaptureAction.allCases.map(QuickCommand.capture)

    var id: String {
        switch self {
        case .open(let activity): "open.\(activity.rawValue)"
        case .clipboard: "clipboard"
        case .settings: "settings"
        case .library: "library"
        case .lockScreen: "lock"
        case .window(let action): "window.\(action.rawValue)"
        case .capture(let action): "capture.\(action.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .open(let activity): "Open \(activity.title)"
        case .clipboard: "Clipboard history"
        case .settings: "jpy settings"
        case .library: "Component library"
        case .lockScreen: "Lock screen"
        case .window(.fill): "Fill the display"
        case .window(.centre): "Centre window"
        case .window(.nextDisplay): "Move to next display"
        case .window(.restore): "Restore window"
        case .window(let action): action.title
        case .capture(let action): action.title
        }
    }

    var detail: String {
        switch self {
        case .window: "Front window"
        case .capture: "Screen"
        case .lockScreen: "Mac"
        default: "jpy"
        }
    }

    var summary: String {
        switch self {
        case .open(let activity): activity.summary
        case .clipboard: "Everything you copied lately. Find it, then paste it."
        case .settings: "Pages, shortcuts, connections and snippets."
        case .library: "Choose which components live in the notch."
        case .lockScreen: "Locks this Mac at once. Your apps keep running."
        case .window(let action): action.summary
        case .capture(let action): action.summary
        }
    }

    var symbol: String {
        switch self {
        case .open(let activity): activity.symbol
        case .clipboard: "clock.arrow.circlepath"
        case .settings: "gearshape.fill"
        case .library: "square.grid.2x2.fill"
        case .lockScreen: "lock.fill"
        case .window: ActivityID.windows.symbol
        case .capture(let action): action.symbol
        }
    }

    /// Other words people type for the same thing.
    var aliases: [String] {
        switch self {
        case .open(let activity): [activity.title]
        case .clipboard: ["Paste history", "Copied"]
        case .settings: ["Preferences"]
        case .library: ["Add component"]
        case .lockScreen: ["Sleep"]
        case .window(let action): ["Window \(action.title)", "Snap \(action.title)"] + action.aliases
        case .capture(let action): action.keywords
        }
    }
}

struct AppEntry: Equatable, Sendable {
    var name: String
    var path: String
    var version: String?

    /// Shown only when an app sits somewhere other than the usual folder.
    var folder: String? {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        return parent == "Applications" ? nil : parent
    }
}

/// A result worked out from the query itself.
struct QuickAnswer: Equatable {
    var symbol: String
    var question: String
    var result: String
    /// Plain form for the pasteboard, without grouping.
    var copy: String
    var note: String?
}

struct QuickItem: Identifiable, Equatable {
    enum Content: Equatable {
        case app(AppEntry), command(QuickCommand), snippet(Snippet), answer(QuickAnswer)
        case action(QuickAction), file(FileEntry), link(QuickLink, query: String), emoji(Emoji)
    }

    static let filePrefix = "file:"
    static let emojiPrefix = "emoji:"

    var content: Content
    /// The web search that ends the list, whatever was typed.
    var isFallback = false

    var id: String {
        switch content {
        case .app(let app): "app:\(app.path)"
        case .command(let command): "command:\(command.id)"
        case .snippet(let snippet): "snippet:\(snippet.id.uuidString)"
        case .answer: "answer"
        case .action: "action"
        case .file(let file): Self.filePrefix + file.path
        case .link(let link, _): isFallback ? "web" : "link:\(link.id.uuidString)"
        case .emoji(let emoji): Self.emojiPrefix + emoji.text
        }
    }

    var title: String {
        switch content {
        case .app(let app): app.name
        case .command(let command): command.title
        case .snippet(let snippet): snippet.name
        case .answer(let answer): answer.result
        case .action(let action): action.title
        case .file(let file): file.name
        case .link(let link, let query): query.isEmpty ? link.name : "Search \(link.name) for “\(query)”"
        case .emoji(let emoji): emoji.name
        }
    }

    var detail: String? {
        switch content {
        case .app(let app): app.folder
        case .command(let command): command.detail
        case .snippet(let snippet): snippet.keyword.isEmpty ? nil : snippet.keyword
        case .answer: nil
        case .action(let action): action.activity.title
        case .file(let file): file.folder
        case .link(let link, let query): query.isEmpty && !link.keyword.isEmpty ? link.keyword : nil
        case .emoji: nil
        }
    }

    /// `pastes` is false when jpy can only copy.
    func primaryTitle(pastes: Bool) -> String {
        switch content {
        case .app, .command(.open), .command(.clipboard), .command(.settings), .command(.library): "Open"
        case .command(.lockScreen): "Lock"
        case .command(.window): "Move"
        case .command(.capture): "Capture"
        case .snippet, .emoji: pastes ? "Paste" : "Copy"
        case .answer: "Copy"
        case .action(let action): action.verb
        case .file, .link: "Open"
        }
    }

    func secondaryTitle(pastes: Bool) -> String? {
        switch content {
        case .app, .file: "Show in Finder"
        case .link: "Copy address"
        case .command, .action: nil
        case .snippet, .emoji: pastes ? "Copy" : nil
        case .answer: pastes ? "Paste" : nil
        }
    }

    var isLink: Bool { if case .link = content { true } else { false } }

    /// Only things that will still be there next time.
    var isRemembered: Bool {
        switch content {
        case .answer, .action: false
        default: !isFallback
        }
    }
}

struct QuickSection: Identifiable, Equatable {
    var title: String
    var items: [QuickItem]
    var id: String { title }
}
