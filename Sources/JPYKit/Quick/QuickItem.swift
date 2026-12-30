import Foundation

/// What Search asks the rest of jpy to do.
enum QuickCommand: Hashable {
    case open(ActivityID, ComponentPlace = .notch), clipboard, settings, library, lockScreen, window(WindowAction)

    static let all: [QuickCommand] = [.clipboard, .settings, .library, .lockScreen]
        + ActivityID.allCases.map { .open($0) }
        + WindowAction.allCases.map(QuickCommand.window)

    var id: String {
        switch self {
        case .open(let activity, _): "open.\(activity.rawValue)"
        case .clipboard: "clipboard"
        case .settings: "settings"
        case .library: "library"
        case .lockScreen: "lock"
        case .window(let action): "window.\(action.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .open(let activity, _): "Open \(activity.title)"
        case .clipboard: "Clipboard history"
        case .settings: "jpy settings"
        case .library: "Component library"
        case .lockScreen: "Lock screen"
        case .window(.fill): "Fill the display"
        case .window(.centre): "Centre window"
        case .window(.nextDisplay): "Move to next display"
        case .window(.restore): "Restore window"
        case .window(let action): action.title
        }
    }

    var detail: String {
        switch self {
        case .open(_, let place): place == .notch ? "In the notch" : "In a window"
        case .window: "Front window"
        case .lockScreen: "Mac"
        default: "jpy"
        }
    }

    var summary: String {
        switch self {
        case .open(let activity, _): activity.summary
        case .clipboard: "Everything you copied lately. Find it, then paste it."
        case .settings: "Pages, shortcuts, connections and snippets."
        case .library: "Choose which components live in the notch."
        case .lockScreen: "Locks this Mac at once. Your apps keep running."
        case .window(let action): action.summary
        }
    }

    var symbol: String {
        switch self {
        case .open(let activity, _): activity.symbol
        case .clipboard: "clock.arrow.circlepath"
        case .settings: "gearshape.fill"
        case .library: "square.grid.2x2.fill"
        case .lockScreen: "lock.fill"
        case .window: ActivityID.windows.symbol
        }
    }

    /// Other words people type for the same thing.
    var aliases: [String] {
        switch self {
        case .open(let activity, _): [activity.title] + activity.searchWords
        case .clipboard: ["Paste history", "Copied"]
        case .settings: ["Preferences"]
        case .library: ["Add component"]
        case .lockScreen: ["Sleep"]
        case .window(let action): ["Window \(action.title)", "Snap \(action.title)"] + action.aliases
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

    /// What VoiceOver says for a result.
    var spoken: String { [title, detail].compactMap { $0 }.joined(separator: ", ") }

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
        case .command(.open(_, let place)): "Open \(place.phrase)"
        case .app, .command(.clipboard), .command(.settings), .command(.library): "Open"
        case .command(.lockScreen): "Lock"
        case .command(.window): "Move"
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
        case .command(.open(_, let place)): "Open \(place.other.phrase)"
        case .command, .action: nil
        case .snippet, .emoji: pastes ? "Copy" : nil
        case .answer: pastes ? "Paste" : nil
        }
    }

    var component: ActivityID? { if case .command(.open(let activity, _)) = content { activity } else { nil } }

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
    /// Drawn as a grid instead of rows.
    var isGrid = false
    var id: String { title }
}

extension ActivityID {
    /// What people type when they do not remember the name.
    var searchWords: [String] {
        switch self {
        case .calendar: ["Meetings", "Agenda", "Events", "Schedule"]
        case .weather: ["Forecast", "Temperature", "Rain"]
        case .timer: ["Stopwatch", "Pomodoro", "Focus session", "Alarm"]
        case .shelf: ["Files", "Drop zone", "Tray"]
        case .agents: ["Claude", "Codex", "Tokens", "Usage limits"]
        case .system: ["CPU", "Memory", "RAM", "Network", "Activity"]
        case .mirror: ["Camera", "Webcam"]
        case .tasks: ["To do", "Todo", "Reminders", "Todoist", "Linear"]
        case .pulls: ["PR", "GitHub", "Code review"]
        case .clipboard: ["Pasteboard", "Copies"]
        case .notes: ["Scratchpad", "Checklist", "Memo"]
        case .clocks: ["Time zones", "World clock", "Planner"]
        case .tools: ["Keep awake", "Caffeine", "Colour picker", "Color picker", "Mute microphone", "Eject disks"]
        case .windows: ["Snap", "Tiling", "Layouts"]
        case .prompter: ["Prompter", "Autocue", "Speech"]
        case .script: ["Shell command", "Terminal"]
        case .devices: ["Battery", "Bluetooth", "Headphones", "AirPods"]
        case .countdown: ["Days until", "Birthday", "Anniversary"]
        }
    }
}
