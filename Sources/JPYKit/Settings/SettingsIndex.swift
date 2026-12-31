import Foundation

/// A page of settings, or one row on it.
struct SettingsHit: Identifiable, Equatable {
    let section: SettingsSection
    /// As written on the page, which is how it is found there. nil for the page itself.
    let row: String?
    fileprivate let words: [String]

    var id: String { "\(section)/\(row ?? "")" }
    var title: String { row ?? section.title }
}

/// Every option by the title of its row. When you add or rename one, change it here too. `SettingsIndexTests` compares both.
enum SettingsIndex {
    static func hits(for query: String, limit: Int = 24) -> [SettingsHit] {
        let wanted = SearchText(query)
        let found = all.enumerated().compactMap { index, entry -> (hit: SettingsHit, score: Double, index: Int)? in
            let title = entry.title.score(wanted)
            // Loose letter matches on words the row does not show look like mistakes.
            let words = entry.words.compactMap { $0.score(wanted) }.filter { $0 >= 0.7 }.max().map { $0 * 0.9 }
            guard let score = [title, words].compactMap({ $0 }).max() else { return nil }
            return (entry.hit, score, index)
        }
        return found.sorted { (-$0.score, $0.index) < (-$1.score, $1.index) }.prefix(limit).map(\.hit)
    }

    static var rows: [SettingsHit] { all.map(\.hit).filter { $0.row != nil } }

    /// Every option of a component and the other words for it.
    static func words(of activity: ActivityID) -> [String] { rows.filter { $0.section == .component(activity) }.flatMap { [$0.title] + $0.words } }

    private static let all: [(hit: SettingsHit, title: SearchText, words: [SearchText])] = {
        let sections = SettingsSection.main.map { SettingsHit(section: $0, row: nil, words: pages[$0] ?? []) }
            + ActivityID.library.map { SettingsHit(section: .component($0), row: nil, words: $0.searchWords + [$0.summary, "Reset \($0.title)", "Undo", "In its own window", "Link"] + ($0.hue == nil ? [] : ["Colour"])) }
        let rows = options.flatMap { section, rows in rows.map { SettingsHit(section: section, row: $0.0, words: $0.1.isEmpty ? [] : $0.1.components(separatedBy: ", ")) } }
        return (sections + rows).map { ($0, SearchText($0.title), $0.words.map(SearchText.init)) }
    }()

    private static let pages: [SettingsSection: [String]] = [
        .general: ["Permissions", "Status", "Allow", "Not working", "Accessibility"],
        .appearance: ["Look", "Theme", "Style", "Colour", "Original", "Mono", "Accent"],
        .library: ["Add component", "Remove component", "Widgets", "Gallery", "Try a component", "Find a component", "Make your own", "What it needs"],
        .pages: ["Arrange", "Order", "Header", "While closed", "Beside the camera", "Bubble", "Halves", "Whole page"],
        .setups: ["Profiles", "Work", "Recording", "Travel", "Export", "Import", "Share", "Save arrangement", "Use by itself", "Automatic", "Schedule", "External display"],
        .connections: ["Accounts", "Tokens", "Subscribe to a calendar"] + ConnectorID.allCases.map(\.title),
        .shortcuts: ["Hotkeys", "Keyboard", "Global keys"],
        .alerts: ["Volume", "Brightness", "Overlay"],
        .about: ["Version", "License", "Source code"],
    ]

    /// Not there before macOS 15.
    private static var translations: [(String, String)] {
        guard #available(macOS 15, *) else { return [] }
        return [("Translate into", "Language, Translation, Translator"), ("Languages on this Mac", "Download, Translation, Offline")]
    }

    /// Not there before macOS 26.
    private static var rewriting: [(String, String)] {
        CopyWriter.system == nil ? [] : [("Rewrite copies", "Apple Intelligence, Spelling, Grammar, Shorten, Tone, Friendlier, Formal")]
    }

    private static let options: [(SettingsSection, [(String, String)])] = [
        (.general, [
            ("Open at login", "Start, Launch, Startup"), ("Open on hover", "Pointer, Mouse"), ("Hover delay", "Speed, Wait"),
            ("Feel a tap when it opens", "Tap the trackpad, Haptic, Feedback, Vibration, Feel"), ("Grow when a file comes near", "Grow for files, Drag, Drop, Shelf"),
            ("Hide in full screen", "Fullscreen, Video, Games"), ("Come back for meetings and timers", "Except meetings and timers, Fullscreen, Calls, Event, Join, Alarm"), ("Tuck away when empty", "Hide, External display, Monitor, No notch, Auto-hide, Menu bar"), ("Show on", "Every display, Monitor, External screen"),
            ("Check for updates", "Version, New version, Release"), ("Check for updates every week", "Check once a week, Update, Automatic"),
            ("Back up", "Backup, Save a backup, Export, Move to another Mac, Transfer"), ("Restore", "Open a backup, Import, New Mac, Migrate"),
            ("Feedback", "Report a bug, Idea, Feature request, Contact, Help, Problem"),
            ("Your data", "Folder, Show in Finder, Files"), ("Leaving jpy", "Uninstall, Delete, Erase everything, Remove"),
        ]),
        (.appearance, [
            ("Colours", "Accent, Monochrome, Black and white"), ("White while closed", "Monochrome, Colour"), ("Letters", "Font, Typeface, Rounded"),
            ("Surface", "Graphite, Black, External display"), ("Shape", "Floating, Pill, Corners, Notch"), ("Height", "Size, External display"),
            ("Calm motion", "Animation, Bounce, Reduce motion"), ("Extra height", "Notch, Size"),
        ]),
        (.pages, [("Leave room for menu bar icons", "Right side, Status icons, Bubble")]),
        (.connections, [("A shared calendar is missing", "Google, Sync, Team calendar")]),
        (.search, translations + [
            ("Answers", "Calculator, Units, Currencies, Exchange rates, Dictionary, Define, Password, QR code, Port"), ("Apps", ""), ("Commands", ""), ("Events and tasks", "Calendar, Reminders"), ("Notes", "Words in notes, Obsidian"), ("Files", "Spotlight"), ("Copied images", "Screenshots, Clipboard, Text in images"),
            ("Links", "Web search, Google, Keyword"), ("Snippets", "Text expansion, Keyword"), ("Order", "Best match"), ("Keywords and shortcuts", "Alias, Hotkey, Abbreviation"), ("Recent things before you type", "Privacy, History"), ("Offer Calendar or Maps for what you copied", "Offer what fits a copy, Clipboard, Date, Address, Suggestion"), ("What you use", "Forget, Privacy, Habits"),
            ("Import from Raycast", "Choose file, Snippets, Quicklinks"), ("Add folder…", "Scripts"), ("Scripts", "Raycast, Script commands, Folder, Shell, Python"), ("Apple Shortcuts", "Shortcuts app, Automation, Siri"),
        ]),
        (.shortcuts, [
            ("Search", "Shortcut, Hotkey, Keyboard"), ("Clipboard history", "Shortcut, Hotkey, Keyboard"), ("Join the next call", "Meeting"), ("Mute or unmute the microphone", "Mic"),
            ("Play or pause the teleprompter", "Play or pause the script, Teleprompter"), ("Start or stop a focus round", "Pomodoro"), ("Switch dark mode", "Light mode, Appearance"), ("Hide or show desktop icons", "Clean desktop"), ("Open today's note", "Daily note, Journal"), ("Lock the keyboard to clean it", "Cleaning, Wipe"), ("Test the internet speed", "Speed test, Bandwidth, Network"), ("Paste one after another", ""),
        ]),
        (.alerts, [
            ("Show volume and brightness in the notch", "Sound, Double, Twice, Hardware alerts, Media keys, Permission, Accessibility"), ("Volume", "Speaker, Mute"),
            ("Display brightness", "Screen"), ("Keyboard light", "Backlight"), ("Show when power is plugged in or out", "Charging, Battery, Connected"),
            ("Low battery alert", "Warning"), ("Battery alert level", "Threshold, Percentage"), ("Alert style", "Number, Bar"), ("Alert duration", "Time, Short, Long"),
            ("Preview alert", "Sample"), ("Play preview", "Example"), ("Hide the ones macOS shows", "Replace system alerts, Media keys, Overlay"),
        ]),
        (.component(.calendar), [
            ("Calendar access", "Permission"), ("What shows while closed", "Beside the camera, While closed"), ("Event appears", "Appears, Minutes before, Notice"), ("Show Join before calls", "Widen for calls, Meetings"), ("Alert on every display", "Full screen, Reminder, Meeting, Late, Snooze, Large"), ("Time left while an event runs", "Remaining, End, While closed"), ("Offer Mirror before calls", "Camera, Meeting, Suggestion"), ("Only in working hours", "Quiet, Weekend"),
            ("Day strip", "Week, Monday, Sunday"), ("Show events of", "List, Days ahead"), ("All-day events", ""), ("Declined events", ""), ("Open calls in", "Browser, Join, Meeting, Google Meet, Safari, Chrome, Firefox"), ("Add new events to", "Default calendar"), ("Sync accounts", "Refresh"),
        ]),
        (.component(.weather), [
            ("Jacket when it feels colder than", "Coat, Clothes, Umbrella, Cold"), ("Current place", "City, Location, Name, Order"), ("Add a place", "City"), ("Default forecast", "Hourly, Daily"), ("What shows while closed", "Beside the camera, Temperature, Rain chance, While closed"),
            ("Rain", "Chance, Forecast"), ("Wind", "Forecast"), ("UV index", "Sun, Forecast"), ("Humidity", "Forecast"), ("Air quality", "AQI, Forecast"),
            ("Sunrise", "Daylight"), ("Sunset", "Daylight"), ("Temperature", "Celsius, Fahrenheit, Unit"), ("Wind speed", "Kilometers, Miles, Unit"),
            ("Rain amount", "Millimeters, Inches, Unit"), ("Air quality index", "US AQI, European AQI"), ("Air quality data by CAMS", "Air quality, Attribution"),
        ]),
        (.component(.timer), [
            ("Focus", "Pomodoro, Length"), ("Break", "Pomodoro, Length"), ("Long break", "Pomodoro, Rounds"), ("Long break length", ""), ("Start breaks by themselves", "Automatic"), ("Hold alerts during focus", "Do not disturb, Quiet, Notifications"), ("Keep rounds in your calendar", "Event, Log, History, Time tracking, Calendar"), ("Add preset", ""),
            ("Sound", "Alarm, Ring"), ("What shows while closed", "Beside the camera, While closed, End time, Name, Several timers"),
        ]),
        (.component(.tasks), [
            ("Group by", ""), ("Sort by", "Priority, Due"), ("Overdue first", ""), ("Show what you finished today", "Done, Completed"), ("Add new tasks to", "Add to, Default list, Reminders"), ("Due, unless you type a date", "Tomorrow"),
            ("What shows while closed", "Beside the camera, While closed, Next task, Privacy"),
        ]),
        (.component(.pulls), [
            ("Owners or repositories", "GitHub, Organizations, Filter"), ("Hide drafts", ""), ("Hide bots", "Automation"), ("Order", "Sort, Attention"), ("Say when checks finish", "Notification, Alert, CI"),
            ("What shows while closed", "Beside the camera, While closed, Reviews, Failing checks"),
        ]),
        (.component(.script), [
            ("Show command", "Select, Shell, Edit, Delete, Order"), ("Add command", "Example, Disk space, Git status, Battery health, Card, Shell, zsh, xbar, SwiftBar"),
            ("Run every", "Interval, Schedule, Refresh"), ("Colour by exit status", "Code, Success, Failure"),
            ("What shows while closed", "Beside the camera, While closed, First line, Exit status"), ("When clicked", "Copy, Open link, Run again"),
            ("Show progress of other programs", "Build, Terminal, jpylive, Live, Folder, zsh"),
        ]),
        (.component(.clocks), [
            ("Add a city", "Time zone, World clock"), ("City", "Home, Your name"), ("Short label", "Home, Abbreviation"), ("Has working hours", "Office hours"), ("Show AM and PM while closed", "12 hour"), ("Left of the camera", "While closed"), ("Right of the camera", "While closed"),
            ("Time format", "12 hour, 24 hour"), ("Whole page opens with", "Planner"),
        ]),
        (.component(.notes), [("Text size", "Font"), ("Count", "Words, Characters"), ("Check spelling", ""), ("Show in Finder", "Files, Folder"),
            ("Folder", "Obsidian, Vault, iCloud Drive, Location, Markdown"), ("Name of today's note", "Daily note, Obsidian, Journal, Date"),
        ]),
        (.component(.countdown), [
            ("Add a date", "Birthday, Holiday"), ("Remind me the day before", "Say it the day before, Reminder, Notification, Alert"), ("Count in", "Weeks, Weekdays"), ("Hours on the last day", ""), ("Order", "Sort"), ("Keep dates that are over", "Past"), ("Tile opens with", "Time passed"), ("What shows while closed", "Beside the camera, While closed, Month, Year"),
        ]),
        (.component(.agents), [
            ("First tool", "Codex, Claude Code"), ("Show first", "Lead with, Limits, Tokens"), ("Chart", "Projects, Usage, Days, Graph"), ("Mark an even pace", "Show even pace mark"), ("Show project names", "Privacy"), ("Turn limits orange at", "Warning"),
            ("Warn about limits", "Notification, Alert"), ("Say when a session is done", "Notification, Finished"), ("Show which session waits for you", "Follow sessions live, Hooks, Waiting, Permission, Terminal"), ("What shows while closed", "Beside the camera, While closed"),
            ("Codex", "Show, Hide"), ("Claude Code", "Show, Hide"), ("Set up in Terminal", "Claude Code limits, Status line, Command"),
            ("Add folder", "Account, CLAUDE_CONFIG_DIR, CODEX_HOME, Path"),
        ]),
        (.component(.system), [
            ("CPU", "Show, Hide, Order, Processor"), ("Memory", "Show, Hide, Order, RAM"), ("Energy", "Show, Hide, Order, Battery"),
            ("Disk", "Show, Hide, Order, Storage"), ("Network", "Show, Hide, Order, Bandwidth"),
            ("Opens with", "Open to, First reading, Default"), ("Refresh every", "Sampling, Update rate, Seconds"),
            ("Network units", "Bits, Bytes, Bandwidth"), ("Top apps", "App count, Processes"),
            ("Left of the camera", "While closed"), ("Right of the camera", "While closed"),
            ("Reading to highlight", "Warning"), ("Highlight high readings", "Warning, Threshold"), ("Warning level", "Limit, Threshold"),
        ]),
        (.component(.prompter), [
            ("Scrolling", "Follow my voice, Move while I speak, Microphone"), ("Speed", "Words a minute"), ("Count down", "Start"), ("Pause while I point at the text", "Hover"), ("Stop after each part", "Takes, Recording, Pause"), ("Use a clicker", "Page Down, Remote, Presenter"), ("Text size", "Font"), ("Column width", "Column, Width"),
            ("Line spacing", ""), ("Highlight", "Word, Line"), ("Mirror the text", "Glass"), ("Hide from screen sharing", "Privacy, Recording"),
        ]),
        (.component(.shelf), [("Remove items after", "Clear items after, Delete, Days"), ("Keep items after dragging them out", ""), ("Always copy", "Move, Drag out, Option"), ("Show downloads", "Progress, Browser, Safari, Chrome, Firefox"), ("Open while dragging", "Drop, Shake"), ("AirDrop", "Drop action"), ("Copy path", "Drop action"), ("Zip", "Drop action, Compress")]),
        (.component(.mirror), [("Camera", "Webcam"), ("Shape", "Circle, Whole picture, Crop"), ("Flip the picture", "Mirrored"), ("Zoom", ""), ("Light around the picture", "Ring light"), ("Put photos", "Shelf, Clipboard")]),
        (.component(.clipboard), rewriting + [
            ("Keep a history", "Turn off, Privacy"), ("Play a sound when something is copied", ""), ("On the tile", "Pinned"), ("Rows", "Compact"), ("Add group", "Pinned groups"), ("Return key", "Return, Paste into the app in front, Copy, Accessibility, \(AppAccess.system.name)"), ("Move used copies to the top", "Order, Sort"),
            ("Paste without formatting", "Plain text, Formatting"), ("Keep copies for", "Days, Delete"), ("Keep at most", "Limit"), ("Clear history…", "Delete, Erase"), ("Add app", "Ignored apps, Passwords"),
        ]),
        (.component(.tools), [
            ("Keep awake", "Caffeine, Sleep"), ("Pick a colour", "Colour picker, Eyedropper"), ("Microphone", "Mute, Mic, Sound input, Input device"), ("Eject disks", "Drives, USB"), ("Plain text", "Formatting, Clipboard"), ("Dark mode", "Light mode, Appearance"), ("Hide desktop icons", "Clean desktop, Files"), ("Lock the keyboard", "Clean, Wipe, Cleaning"), ("Add a shortcut", "Apple Shortcuts, Shortcuts app, Automation, Button, Siri"),
            ("Usual length", "Keep awake, Caffeine"), ("Sound output", "Speakers, Headphones, Volume"), ("Keep the display on too", "Keep awake"), ("Stop on low battery", "Keep awake"), ("Pause while locked", "Keep awake, Lock screen, Sleep, Battery"), ("Copy colours as", "Colour format, Hex"),
        ]),
        (.component(.windows), [("Space between windows", "Gap, Margin"), ("Layouts on the tile", "Halves, Thirds, Quarters"), ("Save windows", "Scenes, Window positions, Arrangement, Workspace, Bring back, Display connects"), ("Left half", "Shortcut"), ("More layouts", "Shortcuts")]),
        (.component(.capture), [
            ("Grab text", "OCR, Copy text"), ("Read a code", "QR, Barcode"), ("Capture an area", "Screenshot"), ("Capture a window", "Screenshot"), ("Capture the screen", "Screenshot"), ("Join wrapped lines", "Paragraphs"),
            ("Put them in", "Clipboard, Shelf, Folder, Save"), ("Format", "PNG, JPEG"), ("Wait first", "Delay, Self timer"), ("Include the pointer", "Cursor, Mouse"), ("Keep on the tile", "Recent pictures, Limit"),
            ("Delete kept pictures", "Clear"), ("Play the camera sound", "Shutter, Mute"),
        ]),
        (.component(.devices), [("This Mac while it charges", "Charger, Watts, Power, Battery full"), ("Low battery", "Warning"), ("Headphones connecting", "AirPods, Audio, Connected, Alert"), ("What shows while closed", "Beside the camera, While closed"), ("Only when it is low", "While closed, Battery")]),
    ]
}
