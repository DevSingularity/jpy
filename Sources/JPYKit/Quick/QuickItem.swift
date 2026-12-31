import Foundation

/// What Search asks the rest of jpy to do.
enum QuickCommand: Hashable {
    case open(ActivityID, ComponentPlace = .notch), clipboard, settings, library, feedback, lockScreen, window(WindowAction), capture(CaptureAction), act(GlobalAction), setup(Setup.ID, name: String)
    case saveScene, scene(WindowScene.ID, name: String), undoScene
    case sleep, emptyClipboard, quit(AppEntry), restart(AppEntry), end(PortProgram), ejectDisks, volume(VolumeChange), output(OutputDevice), connect(Device)

    static let all: [QuickCommand] = [.clipboard, .settings, .library, .feedback, .lockScreen, .sleep, .emptyClipboard, .ejectDisks, .volume(.up), .volume(.down), .volume(.mute)] + GlobalAction.allCases.map(QuickCommand.act)
        + ActivityID.allCases.map { .open($0) }
        + WindowAction.allCases.map(QuickCommand.window) + [.saveScene]
        + CaptureAction.allCases.map(QuickCommand.capture)

    var id: String {
        switch self {
        case .open(let activity, _): "open.\(activity.rawValue)"
        case .clipboard: "clipboard"
        case .settings: "settings"
        case .library: "library"
        case .feedback: "feedback"
        case .lockScreen: "lock"
        case .window(let action): "window.\(action.rawValue)"
        case .capture(let action): "capture.\(action.rawValue)"
        case .act(let action): "act.\(action.rawValue)"
        case .setup(let id, _): "setup.\(id.uuidString)"
        case .saveScene: "saveScene"
        case .scene(let id, _): "scene.\(id.uuidString)"
        case .undoScene: "undoScene"
        case .sleep: "sleep"
        case .emptyClipboard: "emptyClipboard"
        case .quit(let app): "quit.\(app.path)"
        case .restart(let app): "restart.\(app.path)"
        case .end(let program): "end.\(program.pid)"
        case .ejectDisks: "ejectDisks"
        case .volume(let change): "volume.\(change.id)"
        case .output(let device): "output.\(device.id)"
        case .connect(let device): "connect.\(device.id)"
        }
    }

    var title: String {
        switch self {
        case .open(let activity, _): "Open \(activity.title)"
        case .clipboard: "Clipboard history"
        case .settings: "jpy settings"
        case .library: "Component library"
        case .feedback: "Send feedback"
        case .lockScreen: "Lock screen"
        case .window(.fill): "Fill the display"
        case .window(.centre): "Centre window"
        case .window(.nextDisplay): "Move to next display"
        case .window(.restore): "Restore window"
        case .window(let action): action.title
        case .capture(let action): action.title
        case .act(let action): action.title
        case .setup(_, let name): "Use \(name)"
        case .saveScene: "Save windows as a scene"
        case .scene(_, let name): "Bring back \(name)"
        case .undoScene: "Undo the last scene"
        case .sleep: "Put this Mac to sleep"
        case .emptyClipboard: "Empty the clipboard"
        case .quit(let app): "Quit \(app.name)"
        case .restart(let app): "Restart \(app.name)"
        case .end(let program): "End \(program.name)"
        case .ejectDisks: "Eject all disks"
        case .volume(let change): change.title
        case .output(let device): "Play sound on \(device.name)"
        case .connect(let device): "Connect \(device.name)"
        }
    }

    var detail: String {
        switch self {
        case .open(_, let place): place == .notch ? "In the notch" : "In a window"
        case .window: "Front window"
        case .capture: "Screen"
        case .lockScreen, .sleep, .ejectDisks: "Mac"
        case .volume: "Sound"
        case .output: "Sound output"
        case .connect: "Bluetooth"
        case .emptyClipboard: "Clipboard"
        case .quit, .restart: "Running app"
        case .end(let program): ["Port \(program.port)", program.folder].compactMap { $0 }.joined(separator: ", ")
        case .act(let action): action.activity.title
        case .setup: "Setup"
        case .scene: "Scene"
        case .saveScene, .undoScene: "Windows"
        default: "jpy"
        }
    }

    var summary: String {
        switch self {
        case .open(let activity, _): activity.summary
        case .clipboard: "Everything you copied lately. Find it, then paste it."
        case .settings: "Pages, shortcuts, connections and snippets."
        case .library: "Add or remove components."
        case .feedback: "Report a bug, ask for something or say anything, with pictures and videos."
        case .lockScreen: "Locks this Mac at once. Your apps keep running."
        case .window(let action): action.summary
        case .capture(let action): action.summary
        case .act(let action): action.summary
        case .setup: "Changes your pages and options to this setup. The one you leave remembers how it was."
        case .saveScene: "Keeps where your windows are now. Then give it a name."
        case .scene: "Puts your open windows where they were. Nothing is opened or closed."
        case .undoScene: "Puts the windows where they were before."
        case .sleep: "Sleeps at once, also while Tools keeps it awake. Nothing is closed."
        case .emptyClipboard: "What you copied last can no longer be pasted. Your history stays."
        case .quit: "It asks you first if something is not saved."
        case .ejectDisks: "Drives, cards and disk images. One that is in use stays."
        case .volume(.up), .volume(.down): "One step. Press Return again for more."
        case .volume: "For the sound output in use now."
        case .output: "Calls and music move there too."
        case .connect: "It has to be on and near this Mac."
        case .restart: "Quits it, then opens it again. It asks you first if something is not saved."
        case .end(let program): "It uses port \(program.port)\(program.folder.map { " and was started in \($0)" } ?? "")."
        }
    }

    /// What to confirm before it ends or deletes something. nil for the rest.
    var question: String? {
        switch self {
        case .emptyClipboard, .quit, .restart, .end: "\(title)?"
        default: nil
        }
    }

    /// False for what only opens something.
    var acts: Bool {
        switch self {
        case .open, .clipboard, .settings, .library, .feedback, .act(.today), .saveScene: false
        default: true
        }
    }

    var verb: String {
        switch self {
        case .open(_, let place): "Open \(place.phrase)"
        case .clipboard, .settings, .library, .feedback: "Open"
        case .lockScreen: "Lock"
        case .window: "Move"
        case .capture: "Capture"
        case .act(.join): "Join"
        case .act(.today): "Open"
        case .act: "Switch"
        case .setup: "Use"
        case .saveScene: "Name"
        case .scene: "Bring back"
        case .undoScene: "Undo"
        case .sleep: "Sleep"
        case .emptyClipboard: "Empty"
        case .quit: "Quit"
        case .restart: "Restart"
        case .end: "End"
        case .ejectDisks: "Eject"
        case .volume(.up): "Turn up"
        case .volume(.down): "Turn down"
        case .volume(.mute): "Switch"
        case .volume(.set): "Set"
        case .output: "Use"
        case .connect: "Connect"
        }
    }

    /// Only for an app that runs, and only once the verb is typed, so an app's own name still means opening it.
    static func forApps(_ key: String, _ apps: () -> [AppEntry]) -> [(command: QuickCommand, app: AppEntry, rest: String)] {
        let words = key.split(separator: " ", maxSplits: 1).map(String.init)
        guard let verb = words.first, ["quit", "close", "restart", "relaunch"].contains(verb) else { return [] }
        let quits = verb == "quit" || verb == "close"
        return apps().map { (quits ? .quit($0) : .restart($0), $0, words.count > 1 ? words[1] : "") }
    }

    var symbol: String {
        switch self {
        case .open(let activity, _): activity.symbol
        case .clipboard: "clock.arrow.circlepath"
        case .settings: "gearshape.fill"
        case .library: "square.grid.2x2.fill"
        case .feedback: "bubble.left.fill"
        case .lockScreen: "lock.fill"
        case .window: ActivityID.windows.symbol
        case .capture(let action): action.symbol
        case .act(let action): action.symbol
        case .setup: SettingsSection.setups.symbol
        case .saveScene, .scene: "rectangle.3.group"
        case .undoScene: "arrow.uturn.backward"
        case .sleep: "moon.fill"
        case .emptyClipboard: "clipboard"
        case .quit: "xmark"
        case .restart: "arrow.clockwise"
        case .end: "network"
        case .ejectDisks: "eject.fill"
        case .volume(let change): change.symbol
        case .output: "hifispeaker.fill"
        case .connect(let device): device.symbol
        }
    }

    /// Other words people type for the same thing.
    var aliases: [String] {
        switch self {
        case .open(let activity, _): [activity.title] + activity.searchWords
        case .clipboard: ["Paste history", "Copied"]
        case .settings: ["Preferences"]
        case .library: ["Add component"]
        case .feedback: ["Report a bug", "Bug report", "Report a problem", "Suggest an idea", "Feature request", "Contact", "Help"]
        case .lockScreen, .quit, .restart, .end, .connect: []
        case .sleep: ["Sleep"]
        case .emptyClipboard: ["Clear clipboard"]
        case .ejectDisks: ["Eject disks", "Unmount disks"]
        case .volume(let change): change.aliases
        case .output(let device): [device.name, "Sound output \(device.name)", "Switch sound to \(device.name)"]
        case .window(let action): ["Window \(action.title)", "Snap \(action.title)"] + action.aliases
        case .capture(let action): action.keywords
        case .act(let action): action.aliases
        case .saveScene: ["Save scene", "New scene", "Save window positions", "Remember windows"]
        case .scene(_, let name): [name, "Scene \(name)", "Windows \(name)", "Restore \(name)"]
        case .undoScene: ["Undo scene", "Undo windows"]
        case .setup(_, let name): [name, "Setup \(name)", "Switch to \(name)"]
        }
    }
}

struct AppEntry: Hashable, Sendable {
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
    /// What Return does with it.
    enum Use: Equatable {
        case copy
        /// Marked, so that no clipboard history keeps it.
        case copyPrivately
        case copyPicture(Data)
        case tryAgain
        case download(TranslationPair)
        /// Still on its way, or only something to know.
        case nothing
    }

    var symbol: String
    var question: String
    var result: String
    /// Plain form for the pasteboard, without grouping.
    var copy: String
    var note: String?
    /// The preview then shows all of `copy` as text to read.
    var isLong = false
    var use = Use.copy

    /// False for what only says how things are.
    var isResult: Bool { [.copy, .copyPrivately].contains(use) || picture != nil }
    var picture: Data? { if case .copyPicture(let data) = use { data } else { nil } }
}

struct QuickItem: Identifiable, Equatable {
    enum Content: Equatable {
        case app(AppEntry), command(QuickCommand), snippet(Snippet), answer(QuickAnswer)
        case action(QuickAction), file(FileEntry), link(QuickLink, query: String), emoji(Emoji)
        case event(QuickEvent), task(TaskItem, due: String?)
        /// A copied image, by the line in it that was looked for.
        case picture(ClipboardItem, line: String)
        case script(SearchScript)
        case note(NoteHit)
        case shortcut(AppleShortcut)
    }

    /// What VoiceOver says for a result.
    var spoken: String {
        if case .answer(let answer) = content, answer.use == .copyPrivately { return answer.question }
        return [title, detail].compactMap { $0 }.joined(separator: ", ")
    }

    static let appPrefix = "app:"
    static let filePrefix = "file:"
    static let scriptPrefix = "script:"
    static let emojiPrefix = "emoji:"
    static let shortcutPrefix = "shortcut:"
    /// The row that ends every search.
    static let webID = "web"

    var content: Content
    /// Offered for whatever was typed, below the results or in place of them.
    var isFallback = false
    /// Only close to what was typed.
    var isGuess = false

    var id: String {
        switch content {
        case .app(let app): Self.appPrefix + app.path
        case .command(let command): "command:\(command.id)"
        case .snippet(let snippet): "snippet:\(snippet.id.uuidString)"
        case .answer: "answer"
        case .action(.stopOne(let timer)): "action:stop.\(timer.place)"
        case .action(.stopAll): "action:stopAll"
        case .action(let action): isFallback ? "action:\(action.activity.rawValue)" : "action"
        case .event(let event): "event:\(event.event.id)"
        case .task(let task, _): "task:\(task.id)"
        case .file(let file): Self.filePrefix + file.path
        case .picture(let item, _): "picture:\(item.id)"
        case .link(let link, _): isFallback ? Self.webID : "link:\(link.id.uuidString)"
        case .emoji(let emoji): Self.emojiPrefix + emoji.text
        case .script(let script): Self.scriptPrefix + script.path
        case .note(let note): "note:\(note.url.path)"
        case .shortcut(let shortcut): Self.shortcutPrefix + shortcut.id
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
        case .picture(_, let line): line
        case .link(let link, let query): query.isEmpty ? link.name : link.isSearch ? "Search \(link.name) for “\(query)”" : "\(link.name) with “\(query)”"
        case .emoji(let emoji): emoji.name
        case .script(let script): script.title
        case .note(let note): note.title
        case .shortcut(let shortcut): shortcut.name
        case .event(let event): event.title
        case .task(let task, _): task.title
        }
    }

    var detail: String? {
        switch content {
        case .app(let app): app.folder
        case .command(let command): command.detail
        case .snippet(let snippet): snippet.keyword.isEmpty ? nil : snippet.keyword
        case .answer: nil
        case .action(.stopOne(let timer)): timer.left
        case .action(.timersFull): "No room for one more"
        case .action(let action): action.activity.title
        case .file(let file): file.folder
        case .picture(let item, _): "\(item.source.name), \(item.shortTime)"
        case .link(let link, let query): query.isEmpty && !link.keyword.isEmpty ? link.keyword : nil
        case .emoji: nil
        case .note(let note): note.line.isEmpty ? "Note" : note.line
        case .shortcut: "Shortcut"
        case .script(let script): script.package ?? URL(fileURLWithPath: script.path).deletingLastPathComponent().lastPathComponent
        case .event(let event): event.when
        case .task(let task, let due): due ?? task.source.title
        }
    }

    /// `pastes` is false when jpy can only copy.
    func primaryTitle(pastes: Bool) -> String {
        switch content {
        case .command(let command): command.verb
        case .app: "Open"
        case .snippet, .emoji, .picture: pastes ? "Paste" : "Copy"
        case .answer(let answer):
            switch answer.use {
            case .copy, .copyPrivately, .nothing: "Copy"
            case .copyPicture: "Copy picture"
            case .tryAgain: "Try again"
            case .download: "Download"
            }
        case .script, .shortcut: "Run"
        case .action(let action): action.verb
        case .file, .link, .note: "Open"
        case .event(let event): event.joins ? "Join" : "Show in Calendar"
        case .task(let task, _): "Open in \(task.source.title)"
        }
    }

    func secondaryTitle(pastes: Bool) -> String? {
        switch content {
        case .app, .file, .script: "Show in Finder"
        // What was copied is on the clipboard already.
        case .link(let link, _): link == .maps ? nil : link.isFile ? "Show in Finder" : "Copy address"
        case .command(.open(_, let place)): "Open \(place.other.phrase)"
        case .command, .action, .task, .note, .shortcut: nil
        case .event(let event): event.joins ? "Show in Calendar" : event.event.meeting == nil ? nil : "Join"
        case .snippet, .emoji, .picture: pastes ? "Copy" : nil
        case .answer(let answer): pastes && answer.isResult ? "Paste" : nil
        }
    }

    /// False for an answer that has nothing to copy yet.
    var isUsable: Bool { if case .answer(let answer) = content { answer.use != .nothing } else { true } }

    var component: ActivityID? { if case .command(.open(let activity, _)) = content { activity } else { nil } }

    var file: FileEntry? { if case .file(let file) = content { file } else { nil } }

    /// What to confirm before it runs. nil for the rest.
    var question: String? {
        switch content {
        case .command(let command): command.question ?? (isGuess && command.acts ? "\(command.title)?" : nil)
        case .script(let script): script.needsConfirmation || isGuess ? "Run \(script.title)?" : nil
        case .shortcut(let shortcut): isGuess ? "Run \(shortcut.name)?" : nil
        default: nil
        }
    }

    var isLink: Bool { if case .link = content { true } else { false } }

    /// Only things that will still be there next time.
    var isRemembered: Bool {
        switch content {
        case .answer, .action, .event, .task, .command(.quit), .command(.restart), .command(.end), .command(.output), .command(.connect), .command(.volume(.set)), .command(.undoScene), .picture, .note: false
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
        case .agents: ["Claude", "Codex", "Tokens", "Usage limits", "Coding sessions"]
        case .system: ["CPU", "Memory", "RAM", "Network", "Activity"]
        case .mirror: ["Camera", "Webcam"]
        case .tasks: ["To do", "Todo"] + connectors.map(\.title)
        case .pulls: ["PR", "GitHub", "Code review"]
        case .clipboard: ["Pasteboard", "Copies"]
        case .notes: ["Scratchpad", "Checklist", "Memo"]
        case .clocks: ["Time zones", "World clock", "Planner"]
        case .tools: ["Keep awake", "Caffeine", "Colour picker", "Color picker", "Mute microphone", "Eject disks", "Desktop icons"]
        case .windows: ["Snap", "Tiling", "Layouts"]
        case .prompter: ["Prompter", "Autocue", "Speech"]
        case .script: ["Shell command", "Terminal"]
        case .devices: ["Battery", "Bluetooth", "Headphones", "AirPods"]
        case .countdown: ["Days until", "Birthday", "Anniversary"]
        case .capture: ["Screenshots", "OCR", "QR codes"]
        }
    }
}
