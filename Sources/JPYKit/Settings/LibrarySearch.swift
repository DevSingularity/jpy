import Foundation

/// Finds a component by its name, by what people call it, and by what it can do.
enum LibrarySearch {
    private struct Entry {
        let activity: ActivityID
        let title: SearchText, names: [SearchText], details: [SearchText]
    }

    private static let entries = ActivityID.library.map { activity in
        let names = activity.searchWords + activity.otherNames + activity.connectors.map(\.title), about = names + [activity.title, activity.summary]
        return Entry(activity: activity, title: SearchText(activity.title), names: (names + [about.joined(separator: " ")]).map(SearchText.init),
                     details: SettingsIndex.words(of: activity).map(SearchText.init))
    }

    /// The best match first. Options only count when no name matches, because many components share them, and mistakes only when nothing else does.
    static func found(_ query: String, for category: ActivityID.Category? = nil) -> [ActivityID] {
        let wanted = SearchText(String(query.prefix(100))), entries = entries.filter { category == nil || $0.activity.category == category }
        guard !wanted.characters.isEmpty else { return entries.map(\.activity) }
        func best(_ score: (Entry) -> Double?) -> [ActivityID] {
            entries.enumerated().compactMap { index, entry in score(entry).map { (entry.activity, $0, index) } }.sorted { (-$0.1, $0.2) < (-$1.1, $1.2) }.map(\.0)
        }
        let tiers: [(Entry) -> Double?] = [
            { entry in ([entry.title.score(wanted).map { $0 + 0.05 }] + entry.names.map { $0.score(wanted) }).compactMap { $0 }.filter { $0 >= 0.7 }.max() },
            { entry in entry.details.compactMap { $0.score(wanted) }.filter { $0 >= 0.7 }.max() },
            { entry in ([entry.title] + entry.names.dropLast()).compactMap { $0.mistakenScore(wanted) }.max() },
        ]
        return tiers.lazy.map(best).first { !$0.isEmpty } ?? []
    }
}

private extension ActivityID {
    /// Widgets of macOS, services and apps people know for the same job. Search has its own words, these add to them.
    var otherNames: [String] {
        switch self {
        case .calendar: ["Up next", "Zoom", "Google Meet", "Teams", "Outlook", "Week"]
        case .weather: ["Umbrella", "Sunrise"]
        case .timer: ["Countdown timer", "Egg timer"]
        case .shelf: ["Drag and drop", "AirDrop", "Dropover", "Compress a video"]
        case .agents: ["Anthropic", "OpenAI", "ChatGPT", "AI"]
        case .system: ["Activity Monitor", "iStat", "Processor", "Disk space", "Speed test", "Internet speed"]
        case .mirror: ["Photo Booth", "Selfie"]
        case .tasks: ["To-do list", "Things"]
        case .pulls: ["Merge requests", "CI"]
        case .clipboard: ["Copy and paste", "Clipboard manager", "Paste"]
        case .notes: ["Stickies", "Sticky notes", "Text", "Apple Notes", "Obsidian"]
        case .clocks: ["Time difference", "Meeting planner"]
        case .tools: ["Amphetamine", "Eyedropper", "Dark mode", "Utilities", "Lock the keyboard", "Clean keyboard", "Microphone", "Apple Shortcuts", "Automation"]
        case .windows: ["Snap windows", "Magnet", "Rectangle", "Split screen", "Window manager"]
        case .prompter: ["Script for a video", "Cue cards"]
        case .script: ["xbar", "SwiftBar", "Bash", "zsh", "Custom widget"]
        case .devices: ["Batteries", "Mouse", "Keyboard", "Connect headphones"]
        case .countdown: ["Event countdown", "Holiday", "Deadline"]
        case .capture: ["Screenshot", "OCR", "TextSniper", "QR code", "Barcode", "Snipping tool"]
        }
    }
}
