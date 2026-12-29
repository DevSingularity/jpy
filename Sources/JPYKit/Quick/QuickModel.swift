import AppKit
import Observation

/// What running a result does to the Mac. Replaced in tests.
@MainActor
struct QuickEffects {
    var exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    var openApp: (String) -> Void = { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: $0), configuration: .init()) }
    var showInFinder: (String) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: $0)]) }
    /// False when macOS does not offer it.
    var lockScreen: () -> Bool = ScreenLock.lock
    var clipboard: () -> String? = { NSPasteboard.general.string(forType: .string) }
    var copy: (String) -> Void = {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString($0, forType: .string)
    }
}

/// Search across apps, commands, snippets and quick answers.
@MainActor @Observable
final class QuickModel {
    var query = "" { didSet { if query != oldValue { failure = nil; refresh() } } }
    private(set) var sections: [QuickSection] = []
    private(set) var selectedID: String?
    private(set) var isLoading = false
    /// Why the last action did not work.
    private(set) var failure: String?
    private(set) var snippets: [Snippet] = []
    /// Saved beside the snippets.
    var options = QuickOptions() {
        didSet {
            guard options != oldValue else { return }
            try? optionsFile?.save(options)
            refresh()
        }
    }
    private(set) var hasUsage = false
    private(set) var snippetFailure: String?
    /// Shortcuts another app holds. Set by whoever owns `HotKeyCenter`.
    var unavailableShortcuts: Set<HotKeyCenter.Action> = []

    /// Runs jpy's own commands. Until it is set, Search leaves them out.
    @ObservationIgnored var perform: ((QuickCommand) -> Void)? { didSet { refresh() } }
    /// Pauses the global shortcuts while a new one is recorded, or they would fire instead.
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let effects: QuickEffects
    @ObservationIgnored private var snippetFile: JSONFile<[Snippet]>?
    @ObservationIgnored private var usageFile: JSONFile<QuickUsage>?
    @ObservationIgnored private var optionsFile: JSONFile<QuickOptions>?
    @ObservationIgnored private var usage = QuickUsage() { didSet { hasUsage = !usage.entries.isEmpty } }
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var apps: [Candidate] = []
    @ObservationIgnored private var scan: Task<Void, Never>?

    private struct Candidate: Sendable {
        let app: AppEntry
        let text: SearchText
    }

    private static let commands = QuickCommand.all.map { command in
        (item: QuickItem(content: .command(command)), title: SearchText(command.title), aliases: command.aliases.map(SearchText.init))
    }

    init(preferences: Preferences, folder: URL = .applicationSupportDirectory.appending(path: "jpy"), effects: QuickEffects? = nil) {
        self.preferences = preferences
        self.effects = effects ?? QuickEffects()
        snippetFile = JSONFile(url: folder.appending(path: "snippets.json"))
        usageFile = JSONFile(url: folder.appending(path: "search-usage.json"))
        optionsFile = JSONFile(url: folder.appending(path: "search-options.json"))
    }

    var isDemo: Bool { frozen != nil }
    private var now: Date { frozen ?? Date() }

    func start() {
        snippets = snippetFile?.load() ?? []
        usage = usageFile?.load() ?? QuickUsage()
        options = optionsFile?.load() ?? QuickOptions()
        rescan()
    }

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        snippetFile = nil
        usageFile = nil
        optionsFile = nil
        perform = { _ in }
        setApps([
            ("Calendar", "", "16.0"), ("Calculator", "", "12.0"), ("Mail", "", "16.0"), ("Maps", "", "3.0"), ("Messages", "", "26.0"),
            ("Music", "", "1.6"), ("Notes", "", "4.13"), ("Photos", "", "11.0"), ("Preview", "", "11.0"), ("Reminders", "", "7.0"),
            ("System Settings", "", "15.0"), ("Terminal", "Utilities/", "2.15"), ("Activity Monitor", "Utilities/", "10.14"),
        ].map { AppEntry(name: $0.0, path: "/System/Applications/\($0.1)\($0.0).app", version: $0.2) })
        snippets = [
            Snippet(name: "Meeting notes", keyword: ";notes", text: "Notes from {date}\n\nDecided:\n\nNext steps:\n"),
            Snippet(name: "Email sign-off", keyword: ";thanks", text: "Thanks for the quick reply. I will get back to you by tomorrow.\n\nBest,\nSam"),
        ]
        usage = QuickUsage()
        let recent = ["command:\(QuickCommand.window(.leftHalf).id)", "snippet:\(snippets[0].id)", "app:/System/Applications/Notes.app", "app:/System/Applications/Mail.app"]
        for (offset, id) in recent.enumerated() { usage.record(id, query: "", at: now.addingTimeInterval(Double(offset))) }
        refresh()
    }

    /// Each visit starts blank, with a fresh look at what is installed.
    func opened() {
        guard !isDemo else { return }
        failure = nil
        query = ""
        refresh()
        rescan()
    }

    /// Returns false when there was nothing to clear, so the panel should close.
    func escape() -> Bool {
        guard !query.isEmpty else { return false }
        query = ""
        return true
    }

    // MARK: Apps

    private func rescan() {
        guard scan == nil else { return }
        isLoading = apps.isEmpty
        scan = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { AppIndex.scan() }.value
            guard let self else { return }
            scan = nil
            isLoading = false
            if found != apps.map(\.app) {
                setApps(found)
                refresh(keepingSelection: true)
            }
        }
    }

    func setApps(_ entries: [AppEntry]) { apps = entries.map { Candidate(app: $0, text: SearchText($0.name)) } }

    // MARK: Results

    var items: [QuickItem] { sections.flatMap(\.items) }
    var selected: QuickItem? { items.first { $0.id == selectedID } }

    func select(_ id: String) { selectedID = id }

    func move(by offset: Int) {
        let items = items
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[(index + offset + items.count) % items.count].id
    }

    private var key: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    private func refresh(keepingSelection: Bool = false) {
        sections = key.isEmpty ? startingSections : matches
        if !keepingSelection || selected == nil { selectedID = sections.first?.items.first?.id }
    }

    private var startingSections: [QuickSection] {
        let known = options.showsRecent ? Dictionary(uniqueKeysWithValues: allItems.map { ($0.id, $0) }) : [:]
        let recent = usage.recent(12).compactMap { known[$0] }.prefix(4)
        let useful: [QuickItem] = (!shows(.commands) ? [] : [.clipboard, .open(.timer), .window(.leftHalf), .window(.fill), .settings]).map { .init(content: .command($0)) }
            + (shows(.snippets) ? snippets : []).prefix(2).map { .init(content: .snippet($0)) }
        let rest = useful.filter { !recent.contains($0) }.prefix(recent.isEmpty ? 7 : 4)
        return [QuickSection(title: "Recent", items: Array(recent)), QuickSection(title: "Useful", items: Array(rest))].filter { !$0.items.isEmpty }
    }

    private var allItems: [QuickItem] {
        (shows(.apps) ? apps : []).map { .init(content: .app($0.app)) } + (shows(.commands) ? Self.commands : []).map(\.item)
            + (shows(.snippets) ? snippets : []).map { .init(content: .snippet($0)) }
    }

    private func shows(_ kind: QuickKind) -> Bool { !options.hidden.contains(kind) && (kind != .commands || perform != nil) }

    private var matches: [QuickSection] {
        let key = key, wanted = SearchText(key), now = now
        typealias Match = (item: QuickItem, score: Double)

        func match(_ item: QuickItem, _ score: Double?) -> Match? {
            score.map { (item, $0 + usage.boost(item.id, query: key, at: now)) }
        }
        func section(_ kind: QuickKind, _ matches: [Match], limit: Int) -> (section: QuickSection, best: Double)? {
            // The sort is not stable, so the title settles ties.
            let sorted = matches.sorted { ($0.score, $1.item.title) > ($1.score, $0.item.title) }.prefix(limit)
            return sorted.first.map { (QuickSection(title: kind.title, items: sorted.map(\.item)), $0.score) }
        }

        func group(_ kind: QuickKind) -> (section: QuickSection, best: Double)? {
            guard shows(kind) else { return nil }
            switch kind {
            // An answer is exact, so it beats any match.
            case .answers: return answer.map { (QuickSection(title: "Answer", items: [.init(content: .answer($0))]), .infinity) }
            case .apps: return section(kind, apps.compactMap { match(.init(content: .app($0.app)), $0.text.score(wanted)) }, limit: 8)
            case .commands: return section(kind, Self.commands.compactMap { command in
                // Loose matches on words the row does not show would look like mistakes.
                let alias = command.aliases.compactMap { $0.score(wanted) }.filter { $0 >= 0.5 }.max().map { $0 * 0.92 }
                return match(command.item, [command.title.score(wanted), alias].compactMap { $0 }.max())
            }, limit: 6)
            case .snippets: return section(kind, snippets.compactMap { snippet in
                let isKeyword = !snippet.keyword.isEmpty && snippet.keyword.lowercased().hasPrefix(key)
                let keyword = isKeyword ? (snippet.keyword.count == key.count ? 1.5 : 0.95) : nil
                return match(.init(content: .snippet(snippet)), [SearchText(snippet.name).score(wanted), keyword].compactMap { $0 }.max())
            }, limit: 5)
            }
        }
        let groups = options.order.compactMap(group)
        return (options.keepsOrder ? groups : groups.sorted { $0.best > $1.best }).map(\.section)
    }

    private var answer: QuickAnswer? {
        if Calculator.looksLikeASum(key) {
            guard case .success(let value) = Calculator.evaluate(key) else { return nil }
            return QuickAnswer(symbol: "equal", question: query.trimmingCharacters(in: CharacterSet(charactersIn: " =")),
                               result: Calculator.format(value), copy: Calculator.format(value, grouping: false))
        }
        return UnitConversion.answer(key) ?? TimeAnswer(now: now).answer(key)
    }

    /// Says why nothing matched when the query was a sum that cannot be worked out.
    var emptyReason: (title: String, message: String) {
        if key.isEmpty { return ("Type to search", options.shown == [.answers] ? "Try 18% of 240, 5 km in miles or time in Tokyo." : "Results appear as you type.") }
        if shows(.answers), Calculator.looksLikeASum(key), case .failure(let failure) = Calculator.evaluate(key) {
            switch failure {
            case .divisionByZero: return ("You cannot divide by zero", "Change the sum to see an answer.")
            case .tooLarge: return ("That number is too large", "Try a smaller power.")
            case .notASum: break
            }
        }
        return ("Nothing matches “\(query.trimmingCharacters(in: .whitespaces))”", shows(.answers) ? "Try an app name, 18% of 240, 5 km in miles or time in Tokyo." : "Try fewer letters.")
    }

    // MARK: Running

    func run(_ item: QuickItem, secondary: Bool = false, paster: Paster) {
        guard !secondary || item.secondaryTitle(pastes: true) != nil else { return }
        if isDemo { return paster.dismiss() }
        if case .app(let app) = item.content, !effects.exists(app.path) {
            failure = "\(app.name) is no longer there."
            return rescan()
        }
        if item.isRemembered {
            usage.record(item.id, query: key, at: now)
            // Losing the ranking is harmless, so a failed save stays quiet.
            try? usageFile?.save(usage)
        }
        switch item.content {
        case .app(let app):
            paster.dismiss()
            secondary ? effects.showInFinder(app.path) : effects.openApp(app.path)
        case .command(.lockScreen):
            guard effects.lockScreen() else { return failure = "macOS did not lock the screen. Press Control Command Q." }
            paster.dismiss()
        case .command(let command): perform?(command)
        case .snippet(let snippet):
            let text = snippet.expanded(clipboard: effects.clipboard)
            if secondary { copy(text, paster) } else { paster.paste { $0.setString(text, forType: .string) } }
        case .answer(let answer):
            if secondary { paster.paste { $0.setString(answer.copy, forType: .string) } } else { copy(answer.copy, paster) }
        }
    }

    /// Clears the ranking and the recent list.
    func forgetUsage() {
        usage = QuickUsage()
        try? usageFile?.save(usage)
        refresh()
    }

    private func copy(_ text: String, _ paster: Paster) {
        effects.copy(text)
        paster.dismiss()
    }

    /// Preview text for a snippet, with the placeholders filled in.
    func preview(_ snippet: Snippet) -> String { snippet.expanded(at: now, clipboard: isDemo ? { "Copied text" } : effects.clipboard) }

    // MARK: Snippets

    func save(_ snippet: Snippet) {
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) { snippets[index] = snippet } else { snippets.append(snippet) }
        saveSnippets()
    }

    func delete(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        saveSnippets()
    }

    private func saveSnippets() {
        do {
            try snippetFile?.save(snippets)
            snippetFailure = nil
        } catch { snippetFailure = "Could not save your snippets. \(error.localizedDescription)" }
        refresh()
    }
}
