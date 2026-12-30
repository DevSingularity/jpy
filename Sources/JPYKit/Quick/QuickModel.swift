import AppKit
import Observation

/// What running a result does to the Mac. Replaced in tests.
@MainActor
struct QuickEffects {
    var exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    var isRisky: (String) -> Bool = RiskyFile.isRisky
    var openApp: (String) -> Void = { NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: $0), configuration: .init()) }
    var showInFinder: (String) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: $0)]) }
    var open: (URL) -> Void = { NSWorkspace.shared.open($0) }
    /// False when macOS does not offer it.
    var lockScreen: () -> Bool = ScreenLock.lock
    var sleep: () -> Bool = MacControl.sleep
    var runningApps: () -> [AppEntry] = MacControl.runningApps
    var quit: (AppEntry, _ reopens: Bool) -> Void = { MacControl.quit($0, reopens: $1) }
    var emptyClipboard: () -> Void = { Clipboard.write { _ in } }
    var ejectDisks: () async -> (text: String, isDone: Bool) = { await MacControl.ejectDisks() }
    /// Quick Look needs the keyboard.
    var comeForward: () -> Void = { NSApp.activate(ignoringOtherApps: true) }
    /// nil when it cannot be changed.
    var changeVolume: (VolumeChange) -> AudioState? = SoundControl.change
    var outputs: () async -> [OutputDevice] = SoundControl.others
    /// False when macOS refuses.
    var useOutput: (OutputDevice) -> Bool = { CoreAudioOutputs().select($0.id) }
    var clipboard: () -> String? = { read(Clipboard.general) }
    var copy: (String) -> Void = { write($0, to: Clipboard.general) }

    /// nil when a password manager or another app marked it as private.
    static func read(_ board: NSPasteboard) -> String? {
        // jpy's own mark only keeps things out of the history. What it copied itself is fine to use.
        let types = ((board.types ?? []) + (board.pasteboardItems ?? []).flatMap(\.types)).filter { $0 != Paster.ownType }
        return ClipboardReader.isPrivate(types) ? nil : board.string(forType: .string)
    }

    /// Marked as jpy's own, so the clipboard history skips it.
    static func write(_ text: String, to board: NSPasteboard) {
        Clipboard.write(to: board, isOwn: true) { $0.setString(text, forType: .string) }
    }
}

/// Search across apps, commands, files, links, snippets and quick answers.
@MainActor @Observable
final class QuickModel {
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            failure = nil
            asked = nil
            outcome = nil
            hasChosen = false
            refresh()
            findFiles()
        }
    }
    private(set) var sections: [QuickSection] = []
    private(set) var selectedID: String?
    private(set) var isLoading = false
    /// The result that waits for a second Return, and since when.
    private var asked: (id: String, time: ContinuousClock.Instant)?
    /// What a command did that leaves Search open, so it can run again.
    private var outcome: (id: String, text: String)?
    /// The file Quick Look is showing.
    var preview: URL? { didSet { if (preview == nil) != (oldValue == nil) { holdOpen(preview != nil) } } }
    /// Why the last action did not work.
    private(set) var failure: String?
    private(set) var snippets: [Snippet] = []
    /// The first one that takes a query also ends every search.
    var links = QuickLink.standard {
        didSet {
            guard links != oldValue else { return }
            store(links, in: linkFile, as: "links")
            refresh(keepingSelection: true)
        }
    }
    /// Saved beside the snippets.
    var options = QuickOptions() {
        didSet {
            guard options != oldValue else { return }
            try? optionsFile?.save(options)
            refresh()
        }
    }
    private(set) var hasUsage = false
    /// Why snippets or links could not be saved.
    private(set) var saveFailure: String?
    /// Shortcuts another app holds. Set by whoever owns `HotKeyCenter`.
    var unavailableShortcuts: Set<HotKeyCenter.Action> = []
    /// What each of those could use instead.
    var freeShortcuts: [HotKeyCenter.Action: [HotKey]] = [:]

    /// Runs jpy's own commands. Until it is set, Search leaves them out.
    @ObservationIgnored var perform: ((QuickCommand) -> Void)? { didSet { refresh() } }
    /// Runs what was typed for a component, and closes the panel or shows its tile. Until it is set, Search leaves these out.
    @ObservationIgnored var act: ((QuickAction) -> Void)? { didSet { refresh() } }
    /// Events and tasks. Until it is set, Search leaves them out.
    @ObservationIgnored var agendaSource: QuickAgendaSource?
    /// What fits the newest copy in the history. The clipboard itself is not read for this, or macOS would ask.
    @ObservationIgnored private var copied: QuickItem?
    @ObservationIgnored private var demoCopy: ClipboardItem?
    /// Keeps the panel open while Quick Look has the keyboard.
    @ObservationIgnored var holdOpen: (Bool) -> Void = { _ in }
    /// The history whose images are searched. Until it is set, Search leaves them out.
    @ObservationIgnored var clipboard: ClipboardModel?
    /// Pauses the global shortcuts while a new one is recorded, or they would fire instead.
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }

    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored var confirmDelay = Duration.milliseconds(400)
    /// How long Return on the web row waits for files.
    @ObservationIgnored var fileWait = Duration.milliseconds(600)
    @ObservationIgnored private let effects: QuickEffects
    @ObservationIgnored private let finder: any FileFinder
    @ObservationIgnored private var linkFile: JSONFile<[QuickLink]>?
    @ObservationIgnored private var snippetFile: JSONFile<[Snippet]>?
    @ObservationIgnored private var usageFile: JSONFile<QuickUsage>?
    @ObservationIgnored private var optionsFile: JSONFile<QuickOptions>?
    @ObservationIgnored private var usage = QuickUsage() { didSet { hasUsage = !usage.entries.isEmpty } }
    @ObservationIgnored private var frozen: Date?
    @ObservationIgnored private var apps: [AppCandidate] = []
    @ObservationIgnored private var scan: Task<Void, Never>?
    @ObservationIgnored private var files: [FileCandidate] = []
    /// Opened again at once, the new Search is there before the old one is gone.
    @ObservationIgnored private var openViews = 0
    @ObservationIgnored private var agenda = QuickAgenda()
    @ObservationIgnored private var agendaLoad: Task<Void, Never>?
    @ObservationIgnored private var outputs: [OutputDevice] = []
    @ObservationIgnored private var pictures: [ClipboardItem] = []
    /// Only while it is running.
    @ObservationIgnored private var fileSearch: Task<Void, Never>?
    @ObservationIgnored private var webSearch: Task<Void, Never>?
    /// Looked up when somebody first types "quit", once per visit.
    @ObservationIgnored private var running: [AppEntry]?
    /// True once someone picks a row, so late results never move the highlight.
    @ObservationIgnored private var hasChosen = false

    init(preferences: Preferences, folder: URL = .applicationSupportDirectory.appending(path: "jpy"), effects: QuickEffects? = nil,
         finder: any FileFinder = SpotlightFiles()) {
        self.preferences = preferences
        self.effects = effects ?? QuickEffects()
        self.finder = finder
        linkFile = JSONFile(url: folder.appending(path: "links.json"))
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
        links = linkFile?.load() ?? QuickLink.standard
        rescan()
    }

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        snippetFile = nil
        usageFile = nil
        optionsFile = nil
        linkFile = nil
        perform = { _ in }
        act = { _ in }
        agenda = QuickAgenda(events: QuickAgenda.demoEvents(at: now), tasks: QuickAgenda.demoTasks)
        files = ["Documents/Budget 2026.xlsx", "Documents/Clients/Budget review.pdf", "Desktop/Notes from Lisbon.md", "Pictures/Calendar cover.png"].map {
            FileCandidate(FileEntry(path: NSHomeDirectory() + "/" + $0, lastUsed: now.addingTimeInterval(-86_400)))
        }
        setApps([
            ("Calendar", "", "16.0"), ("Calculator", "", "12.0"), ("Mail", "", "16.0"), ("Maps", "", "3.0"), ("Messages", "", "26.0"),
            ("Music", "", "1.6"), ("Notes", "", "4.13"), ("Photos", "", "11.0"), ("Preview", "", "11.0"), ("Reminders", "", "7.0"),
            ("System Settings", "", "15.0"), ("Terminal", "Utilities/", "2.15"), ("Activity Monitor", "Utilities/", "10.14"),
        ].map { AppEntry(name: $0.0, path: "/System/Applications/\($0.1)\($0.0).app", version: $0.2) })
        snippets = [
            Snippet(name: "Meeting notes", keyword: ";notes", text: "Notes from {date}\n\nDecided:\n\nNext steps:\n"),
            Snippet(name: "Email sign-off", keyword: ";thanks", text: "Thanks for the quick reply. I will get back to you by tomorrow.\n\nBest,\nSam"),
        ]
        outputs = [OutputDevice(id: 2, name: "Maya's earbuds"), OutputDevice(id: 3, name: "Studio Display")]
        loadPictures()
        usage = QuickUsage()
        let recent = ["command:\(QuickCommand.open(.mirror).id)", "command:\(QuickCommand.open(.clocks).id)", "snippet:\(snippets[0].id)", "app:/System/Applications/Notes.app", "app:/System/Applications/Mail.app"]
        for (offset, id) in recent.enumerated() { usage.record(id, query: "", at: now.addingTimeInterval(Double(offset))) }
        refresh()
    }

    /// As if this had been copied a minute ago, for renders.
    func offerDemo(_ text: String) {
        demoCopy = ClipboardItem(id: "demo", kind: .text, text: text, source: .unknown, date: now.addingTimeInterval(-60))
        findCopied()
        refresh()
    }

    /// Each visit starts blank, with a fresh look at what is installed.
    func opened() {
        openViews += 1
        guard !isDemo else { return }
        failure = nil
        asked = nil
        outcome = nil
        running = nil
        query = ""
        findCopied()
        loadPictures()
        refresh()
        rescan()
        loadAgenda()
        Task { outputs = await effects.outputs() }
        // Ready before anyone types a colon.
        Task.detached(priority: .utility) { _ = EmojiIndex.shared }
    }

    /// Once for each visit, so nothing moves while someone looks.
    func findCopied() {
        // Used copies can stand above newer ones.
        let newest = demoCopy ?? clipboard?.items.prefix(9).max { $0.date < $1.date }
        copied = options.offersCopied && options.showsRecent ? CopiedOffer.item(for: newest, at: now, acting: acting) : nil
    }

    private var acting: Set<ActivityID> { act == nil ? [] : isDemo ? Set(ActivityID.allCases) : preferences.values.inUse }

    /// Nothing may search once the panel is gone.
    func closed() {
        openViews = max(0, openViews - 1)
        guard !isDemo, openViews == 0 else { return }
        fileSearch?.cancel()
        files = []
        pictures = []
        preview = nil
        agendaLoad?.cancel()
        agenda = QuickAgenda()
        copied = nil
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

    private func loadAgenda() {
        guard let agendaSource, matcher.shows(.agenda) else { return }
        agendaLoad?.cancel()
        agendaLoad = Task { [weak self] in
            let found = await agendaSource.load()
            guard let self, !Task.isCancelled else { return }
            agenda = found
            if !key.isEmpty { refresh(keepingSelection: hasChosen) }
        }
    }

    private func loadPictures() { pictures = clipboard?.items.filter { $0.kind == .image && $0.found?.isEmpty == false } ?? [] }

    func setApps(_ entries: [AppEntry]) { apps = entries.map(AppCandidate.init) }

    // MARK: Files

    /// Waits for a pause in the typing. Files already found stay while they still match, so the list does not flicker.
    private func findFiles() {
        fileSearch?.cancel()
        guard !isDemo else { return }
        guard matcher.shows(.files), let words = QuickMatcher.fileWords(query) else { return files = [] }
        fileSearch = Task { [weak self, finder] in
            try? await Task.sleep(for: .milliseconds(30))
            var found: [FileEntry] = []
            for opened in [true, false] {
                guard !Task.isCancelled else { return }
                let more = await finder.files(named: words, opened: opened)
                guard let self, !Task.isCancelled else { return }
                var known = Set(found.map(\.path))
                found += more.filter { known.insert($0.path).inserted }
                // The old ones stay on screen until the search is complete.
                let all = opened ? found + files.map(\.file).filter { !known.contains($0.path) } : found
                let ready = await Task.detached(priority: .userInitiated) { FileCandidate.list(all) }.value
                guard !Task.isCancelled else { return }
                files = ready
                refresh(keepingSelection: hasChosen)
            }
            self?.fileSearch = nil
        }
    }

    // MARK: Results

    var items: [QuickItem] { sections.flatMap(\.items) }
    /// Said aloud when the choice changes: the result, or why there is none.
    var spokenSelection: String { question.map { "\($0) Press Return again." } ?? result ?? selected?.spoken ?? (isLoading ? "" : emptyReason.title) }
    var selected: QuickItem? { items.first { $0.id == selectedID } }

    /// Set while the selected result waits for a second Return.
    var question: String? {
        guard let asked, asked.id == selectedID, case .command(let command)? = selected?.content else { return nil }
        return command.question
    }

    /// What the selected command just did.
    var result: String? { outcome.flatMap { $0.id == selectedID ? $0.text : nil } }

    func select(_ id: String) {
        hasChosen = true
        if id != outcome?.id { outcome = nil }
        if id != asked?.id { asked = nil }
        selectedID = id
    }

    func move(_ direction: QuickMove) {
        let items = items
        guard !items.isEmpty else { return }
        let index = items.firstIndex { $0.id == selectedID } ?? 0
        hasChosen = true
        asked = nil
        outcome = nil
        selectedID = items[direction.target(from: index, grid: sections.first { $0.isGrid }?.items.count ?? 0, count: items.count)].id
    }

    /// Rows that Command and a digit run. The grid shows no digits, so it has none.
    var numbered: [QuickItem] { Array(sections.filter { !$0.isGrid }.flatMap(\.items).prefix(9)) }

    private var key: String { query.trimmingCharacters(in: .whitespaces).lowercased() }

    private var matcher: QuickMatcher {
        QuickMatcher(apps: apps, snippets: snippets, links: links, files: files, agenda: agenda,
                     setups: preferences.values.setups.filter { $0.id != preferences.values.activeSetup }, copied: copied, running: { [self] in runningApps() }, outputs: outputs, pictures: pictures, usage: usage, options: options, hasCommands: perform != nil,
                     acting: acting,
                     place: preferences.values.place, now: now)
    }

    private func runningApps() -> [AppEntry] {
        if isDemo { return ["Mail", "Notes"].map { AppEntry(name: $0, path: "/System/Applications/\($0).app", version: nil) } }
        let found = running ?? effects.runningApps()
        running = found
        return found
    }

    private func refresh(keepingSelection: Bool = false) {
        sections = key.isEmpty ? matcher.starting : matcher.sections(for: query)
        if !keepingSelection || selected == nil { selectedID = sections.first?.items.first?.id }
    }

    /// Says why nothing matched when the query was a sum that cannot be worked out.
    var emptyReason: (title: String, message: String) {
        if key.isEmpty { return ("Type to search", options.shown == [.answers] ? "Try 18% of 240, 5 km in miles or time in Tokyo." : "Results appear as you type.") }
        if matcher.shows(.answers), Calculator.looksLikeASum(key), case .failure(let failure) = Calculator.evaluate(key) {
            switch failure {
            case .divisionByZero: return ("You cannot divide by zero", "Change the sum to see an answer.")
            case .tooLarge: return ("That number is too large", "Try a smaller power.")
            case .tooSmall: return ("That number is too close to zero", "Try a smaller power.")
            case .notASum: break
            }
        }
        if Emoji.query(in: query) != nil { return ("No emoji or symbol with that name", "Try another word, such as :heart or :arrow.") }
        return ("Nothing matches “\(query.trimmingCharacters(in: .whitespaces))”", matcher.shows(.answers) ? "Try an app name, 18% of 240, 5 km in miles or time in Tokyo." : "Try fewer letters.")
    }

    // MARK: Running

    /// True for a file that Search shows in Finder, because opening it can run something.
    func onlyReveals(_ item: QuickItem) -> Bool { if case .file(let file) = item.content { effects.isRisky(file.path) } else { false } }

    func primaryTitle(_ item: QuickItem, pastes: Bool) -> String { onlyReveals(item) ? "Show in Finder" : item.primaryTitle(pastes: pastes) }
    func secondaryTitle(_ item: QuickItem, pastes: Bool) -> String? { onlyReveals(item) ? nil : item.secondaryTitle(pastes: pastes) }

    func run(_ item: QuickItem, secondary: Bool = false, paster: Paster) {
        guard !secondary || secondaryTitle(item, pastes: true) != nil else { return }
        if case .command(let command) = item.content, command.question != nil {
            // The second click of a double click is not an answer.
            guard let asked, asked.id == item.id else {
                // Command and a digit can run a row that is not chosen, and the question shows on the chosen one.
                select(item.id)
                return self.asked = (item.id, .now)
            }
            guard asked.time.duration(to: .now) > confirmDelay else { return }
        }
        if isDemo { return paster.dismiss() }
        if case .link = item.content, item.isFallback, item.id == selectedID, !hasChosen, !secondary, let fileSearch, !fileSearch.isCancelled {
            return searchWeb(item, after: fileSearch, paster: paster)
        }
        switch item.content {
        case .app(let app) where !effects.exists(app.path):
            failure = "\(app.name) is no longer there."
            return rescan()
        case .file(let file) where !effects.exists(file.path):
            return failure = "\(file.name) is no longer there."
        case .link(let link, let query) where link.url(for: query) == nil:
            return failure = "The address of \(link.name) does not work. Check it in Settings."
        default: break
        }
        if item.isRemembered {
            // What was searched on the web is nobody's business.
            usage.record(item.id, query: item.isLink ? "" : key, at: now)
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
        case .command(.sleep):
            guard effects.sleep() else { return failure = "macOS did not sleep. Use the Apple menu." }
            paster.dismiss()
        case .command(.ejectDisks): ejectDisks(item.id)
        case .command(.volume(let change)):
            guard let state = effects.changeVolume(change) else { return failure = "This sound output has no volume to change." }
            if case .set = change { paster.dismiss() } else { (failure, outcome) = (nil, (item.id, state.spoken)) }
        case .command(.output(let device)):
            guard effects.useOutput(device) else { return failure = "macOS did not switch to \(device.name)." }
            paster.dismiss()
        case .command(.emptyClipboard):
            effects.emptyClipboard()
            paster.dismiss()
        case .command(.quit(let app)):
            paster.dismiss()
            effects.quit(app, false)
        case .command(.restart(let app)):
            paster.dismiss()
            effects.quit(app, true)
        case .command(.open(let activity, let place)): perform?(.open(activity, secondary ? place.other : place))
        case .command(let command): perform?(command)
        case .action(let action): act?(action)
        case .event(let event):
            paster.dismiss()
            event.joins != secondary ? agendaSource?.join(event.event) : agendaSource?.show(event.event)
        case .task(let task, _):
            paster.dismiss()
            agendaSource?.open(task)
        case .file(let file):
            paster.dismiss()
            secondary || effects.isRisky(file.path) ? effects.showInFinder(file.path) : effects.open(URL(fileURLWithPath: file.path))
        case .picture(let picture, _):
            if secondary { clipboard?.copy(picture, dismiss: paster.dismiss) } else { clipboard?.paste(picture, with: paster) }
        case .link(let link, let query):
            guard let url = link.url(for: query) else { return }
            if secondary { return copy(url.absoluteString, paster) }
            paster.dismiss()
            effects.open(url)
        case .snippet(let snippet):
            let text = snippet.expanded(clipboard: effects.clipboard)
            if secondary { copy(text, paster) } else { paster.paste { $0.setString(text, forType: .string) } }
        case .emoji(let emoji):
            if secondary { copy(emoji.text, paster) } else { paster.paste { $0.setString(emoji.text, forType: .string) } }
        case .answer(let answer):
            if secondary { paster.paste { $0.setString(answer.copy, forType: .string) } } else { copy(answer.copy, paster) }
        }
    }

    /// Return is often faster than Spotlight, and the name of a file is nobody's business on the web.
    /// When a file turns up it is chosen instead, and waits for a Return of its own.
    private func searchWeb(_ item: QuickItem, after files: Task<Void, Never>, paster: Paster) {
        webSearch?.cancel()
        webSearch = Task {
            let end = ContinuousClock.now + fileWait
            while fileSearch == files, !files.isCancelled, .now < end { try? await Task.sleep(for: .milliseconds(10)) }
            guard !Task.isCancelled, !files.isCancelled, selectedID == item.id else { return }
            hasChosen = true
            run(item, paster: paster)
        }
    }

    private func ejectDisks(_ id: String) {
        guard outcome?.text != Self.ejecting else { return }
        (failure, outcome) = (nil, (id, Self.ejecting))
        Task {
            let (text, isDone) = await effects.ejectDisks()
            // Somebody has moved on.
            guard outcome?.id == id else { return }
            if isDone { outcome = (id, text) } else { (failure, outcome) = (text, nil) }
        }
    }

    private static let ejecting = "Ejecting. This can take a moment."

    func copyPath(_ file: FileEntry, paster: Paster) {
        if isDemo { return paster.dismiss() }
        copy(file.path, paster)
    }

    /// Shows the file without opening it, or puts it away again.
    func look(at file: FileEntry) {
        guard preview == nil else { return preview = nil }
        guard !isDemo else { return }
        guard effects.exists(file.path) else { return failure = "\(file.name) is no longer there." }
        preview = URL(fileURLWithPath: file.path)
        effects.comeForward()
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

    /// For text saved from elsewhere, such as the clipboard. The same text is not added twice. False when it could not be saved.
    func addSnippet(name: String, text: String) -> Bool {
        let snippet = Snippet(name: name, text: text, keepsPlaceholders: Snippet.hasPlaceholder(text) ? true : nil)
        if !snippets.contains(where: { $0.text == text && $0.keepsPlaceholders == snippet.keepsPlaceholders }) { save(snippet) }
        return saveFailure == nil
    }

    func add(_ found: RaycastImport) {
        if !found.snippets.isEmpty {
            snippets += found.snippets
            saveSnippets()
            // Saving the links would clear the message about this.
            guard saveFailure == nil else { return }
        }
        if !found.links.isEmpty { links += found.links }
    }

    func delete(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        saveSnippets()
    }

    private func saveSnippets() {
        store(snippets, in: snippetFile, as: "snippets")
        refresh()
    }

    func save(_ link: QuickLink) {
        if let index = links.firstIndex(where: { $0.id == link.id }) { links[index] = link } else { links.append(link) }
    }

    private func store<Value: Codable>(_ value: Value, in file: JSONFile<Value>?, as name: String) {
        do {
            try file?.save(value)
            saveFailure = nil
        } catch { saveFailure = "Could not save your \(name). \(error.localizedDescription)" }
    }
}
