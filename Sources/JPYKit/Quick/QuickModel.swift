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
    var openWith: (URL, _ app: String) -> Void = { NSWorkspace.shared.open([$0], withApplicationAt: URL(fileURLWithPath: $1), configuration: .init()) }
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
    var runScript: (String) async -> ScriptOutput? = { await ScriptRunner.commands.run($0) }
    var define: (String) async -> String? = DictionaryLookup.definition
    var programs: (UInt16) async -> [PortProgram] = { port in await Task.detached(priority: .userInitiated) { PortProgram.listening(on: port) }.value }
    /// False when it goes on.
    var end: (PortProgram) async -> Bool = { await $0.end() }
    var copyAnswer: (QuickAnswer) -> Void = { answer in Clipboard.write(isOwn: true) { write(answer, on: $0) } }
    var copyFile: (String) -> Void = { path in Clipboard.write { _ = $0.writeObjects([URL(fileURLWithPath: path) as NSURL]) } }

    /// nil when a password manager or another app marked it as private.
    static func read(_ board: NSPasteboard) -> String? {
        // jpy's own mark only keeps things out of the history. What it copied itself is fine to use.
        let types = ((board.types ?? []) + (board.pasteboardItems ?? []).flatMap(\.types)).filter { $0 != Paster.ownType }
        return ClipboardReader.isPrivate(types) ? nil : board.string(forType: .string)
    }

    /// A code goes as a picture. A password is marked the way password managers do, see nspasteboard.org.
    static func write(_ answer: QuickAnswer, on board: NSPasteboard) {
        if let picture = answer.picture { board.setData(picture, forType: .png) } else { board.setString(answer.copy, forType: .string) }
        if answer.use == .copyPrivately { board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")) }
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
            filling = nil
            pane = .preview
            asked = nil
            outcome = nil
            hasChosen = false
            called = nil
            typedAt = .now
            webSearch?.cancel()
            webSearch = nil
            matcher.shows(.answers) ? late.ask(query) : late.cancel()
            findNotes()
            findShortcuts()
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
    /// Set while the blanks of a result are asked. The field then belongs to them.
    private(set) var filling: QuickFilling?
    var pane = QuickPane.preview
    /// Scripts with a header in the folders people added.
    private(set) var scripts: [SearchScript] = []
    /// What the last script with a full output printed. nil while it runs.
    private(set) var output: ScriptOutput?
    /// By the result that started it. One script never runs twice at the same time.
    private var scriptRuns: [String: Task<Void, Never>] = [:]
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
            translator.chosen = options.translatesInto
            if options.scriptFolders != oldValue.scriptFolders { loadScripts() }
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
    /// Headphones and speakers. Until it is set, Search leaves them out.
    @ObservationIgnored var devices: QuickDevices?
    /// The timers that run now. Until it is set, Search knows of none.
    @ObservationIgnored var timers: () -> QuickTimers = { QuickTimers() }
    /// Looked up when somebody first types "connect", once per visit.
    @ObservationIgnored private var away: [Device]?
    /// From the Shortcuts app. Until it is set, Search leaves them out.
    @ObservationIgnored var shortcuts: AppleShortcuts?
    /// What Windows offers right now.
    @ObservationIgnored var scenes: () -> [QuickCommand] = { [] }
    /// Read when somebody first types, once per visit.
    @ObservationIgnored private var hasReadShortcuts = false
    /// Notes by the words in them.
    @ObservationIgnored let notes = QuickNotes()
    /// What fits the newest copy in the history. The clipboard itself is not read for this, or macOS would ask.
    @ObservationIgnored private var copied: QuickItem?
    @ObservationIgnored private var demoCopy: ClipboardItem?
    /// Keeps the panel open while Quick Look has the keyboard.
    @ObservationIgnored var holdOpen: (Bool) -> Void = { _ in }
    /// The history whose images are searched. Until it is set, Search leaves them out.
    @ObservationIgnored var clipboard: ClipboardModel?
    /// Pauses the global shortcuts while a new one is recorded, or they would fire instead.
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }
    /// Opens Settings where snippets and links are.
    @ObservationIgnored var editInSettings: () -> Void = {} { didSet { translator.openSettings = editInSettings } }
    /// Shows a line beside the camera, for a script that ends after Search closed.
    @ObservationIgnored var say: (_ text: String, _ works: Bool) -> Void = { _, _ in }
    @ObservationIgnored private var scriptScan: Task<Void, Never>?
    @ObservationIgnored private var isOpen = false
    /// Something ran and the panel fades. A second click or Return still reaches it, and may not run anything.
    @ObservationIgnored private var isLeaving = false
    /// Its shortcut was pressed, and it has something to ask or to say first.
    @ObservationIgnored private var waiting: (title: String, item: QuickItem?, problem: String?)?
    /// The one whose shortcut opened Search. First in the list, because another can have the same name or its kind can be hidden.
    @ObservationIgnored private var called: QuickItem?
    @ObservationIgnored private var typedAt = ContinuousClock.now
    @ObservationIgnored private var lastStart: (id: String, time: ContinuousClock.Instant)?

    @ObservationIgnored let preferences: Preferences
    /// The clipboard history uses the same one.
    @ObservationIgnored let translator: Translator
    @ObservationIgnored private let late: LateAnswers
    @ObservationIgnored var confirmDelay = Duration.milliseconds(400)
    /// How long Return on the web row waits for files.
    @ObservationIgnored var fileWait = Duration.milliseconds(600)
    @ObservationIgnored private let effects: QuickEffects
    @ObservationIgnored private let finder: any FileFinder
    @ObservationIgnored private var linkFile: JSONFile<[QuickLink]>?
    @ObservationIgnored private var snippetFile: JSONFile<[Snippet]>?
    @ObservationIgnored private(set) var snippetDrafts: SheetDrafts<Snippet>?
    @ObservationIgnored private(set) var linkDrafts: SheetDrafts<QuickLink>?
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
         finder: any FileFinder = SpotlightFiles(), translator: Translator? = nil, rates: ExchangeRates? = nil) {
        self.preferences = preferences
        self.effects = effects ?? QuickEffects()
        self.translator = translator ?? Translator(engine: .system)
        late = LateAnswers(translator: self.translator, rates: rates ?? ExchangeRates(folder: folder), effects: self.effects)
        self.finder = finder
        linkFile = JSONFile(url: folder.appending(path: "links.json"))
        snippetFile = JSONFile(url: folder.appending(path: "snippets.json"))
        snippetDrafts = SheetDrafts(url: folder.appending(path: "snippet-drafts.json"))
        linkDrafts = SheetDrafts(url: folder.appending(path: "link-drafts.json"))
        usageFile = JSONFile(url: folder.appending(path: "search-usage.json"))
        optionsFile = JSONFile(url: folder.appending(path: "search-options.json"))
        late.changed = { [weak self] in
            guard let self else { return }
            refresh(keepingSelection: hasChosen)
        }
    }

    var isDemo: Bool { frozen != nil }
    private var now: Date { frozen ?? Date() }

    func start() {
        snippets = snippetFile?.load() ?? []
        usage = usageFile?.load() ?? QuickUsage()
        options = optionsFile?.load() ?? QuickOptions()
        links = linkFile?.load() ?? QuickLink.standard
        rescan()
        loadScripts()
    }

    func loadDemo() {
        frozen = Date(timeIntervalSinceReferenceDate: 800_000_000)
        (snippetFile, snippetDrafts, linkDrafts) = (nil, nil, nil)
        usageFile = nil
        optionsFile = nil
        linkFile = nil
        perform = { _ in }
        act = { _ in }
        late.loadDemo()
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
        (isOpen, isLeaving) = (true, false)
        failure = nil
        asked = nil
        outcome = nil
        filling = nil
        pane = .preview
        running = nil
        away = nil
        hasReadShortcuts = false
        query = ""
        askWaiting()
        findCopied()
        loadPictures()
        refresh()
        rescan()
        loadScripts()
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
        // A script that runs goes on, and says how it ended in the notch.
        (isOpen, isLeaving, output) = (false, false, nil)
        fileSearch?.cancel()
        webSearch?.cancel()
        late.cancel()
        notes.close()
        files = []
        pictures = []
        preview = nil
        agendaLoad?.cancel()
        agenda = QuickAgenda()
        copied = nil
    }

    /// Returns false when there was nothing to clear, so the panel should close.
    func escape() -> Bool {
        guard filling == nil else {
            (filling, failure) = (nil, nil)
            return true
        }
        if isRunningScript {
            stopScript()
            if pane == .preview { return true }
        }
        guard pane == .preview else {
            (pane, output) = (.preview, nil)
            return true
        }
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

    /// To open a link with.
    var appNames: [String] { apps.map(\.app.name) }

    private func loadScripts() {
        let folders = options.scriptFolders
        guard !isDemo, !folders.isEmpty || !scripts.isEmpty else { return }
        scriptScan?.cancel()
        scriptScan = Task { [weak self] in
            let found = await Task.detached(priority: .userInitiated) { SearchScript.all(in: folders) }.value
            guard let self, !Task.isCancelled, found != scripts else { return }
            scripts = found
            refresh(keepingSelection: true)
        }
    }

    // MARK: Notes

    private func findNotes() {
        let words = matcher.shows(.notes) ? NoteSearch.words(query) : nil
        if isDemo { return notes.loadDemo(words) }
        notes.find(words) { [weak self] in self.map { $0.refresh(keepingSelection: $0.hasChosen) } }
    }

    // MARK: Shortcuts

    /// What is on screen keeps its place, so Return never runs one that has only just arrived.
    private func findShortcuts() {
        guard let shortcuts, !isDemo, !hasReadShortcuts, !key.isEmpty, !options.hidden.contains(.shortcuts) else { return }
        hasReadShortcuts = true
        Task {
            let old = shortcuts.all
            await shortcuts.load()
            if shortcuts.all != old { refresh(keepingSelection: true) }
        }
    }

    func isRunning(_ item: QuickItem) -> Bool { if case .shortcut(let shortcut) = item.content { shortcuts?.isRunning(shortcut) == true } else { scriptRuns[item.id] != nil } }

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
            guard let self else { return }
            fileSearch = nil
            // Return works at once now, so there is nothing left to ask.
            if asked?.id == QuickItem.webID { asked = nil }
        }
    }

    // MARK: Results

    var items: [QuickItem] { sections.flatMap(\.items) }
    /// Said aloud when the choice changes: the result, or why there is none.
    var spokenSelection: String { filling.map(\.spoken) ?? question.map { "\($0) Press Return again." } ?? result ?? selected?.spoken ?? (isLoading ? "" : emptyReason.title) }
    var selected: QuickItem? { items.first { $0.id == selectedID } }

    /// Set while the selected result waits for a second Return.
    var question: String? {
        guard let asked, asked.id == selectedID else { return nil }
        return selected?.question ?? (asked.id == QuickItem.webID ? "Still looking on this Mac. Search the web?" : nil)
    }

    /// The keyboard stays in the field, so VoiceOver notices nothing else by itself.
    func spoken(pastes: Bool) -> String {
        if let failure { return failure }
        switch pane {
        case .preview: return spokenSelection
        case .actions(let item, let place):
            let all = actions(for: item, pastes: pastes).flatMap { $0 }
            return all.indices.contains(place) ? all[place].title : ""
        case .recording(let item, _): return "Press the new keys for \(item.title)"
        case .output(let item, _): return "\(item.title): \(output?.summary ?? "Running")"
        }
    }

    /// What a script or a command on screen is about.
    private var shownID: String? { if case .output(let item, _) = pane { item.id } else { selectedID } }

    /// True while the script on screen runs.
    var isRunningScript: Bool { shownID.map { scriptRuns[$0] != nil } ?? false }

    /// What the selected command just did.
    var result: String? { isRunningScript ? "Running" : outcome.flatMap { $0.id == selectedID ? $0.text : nil } }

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
        QuickMatcher(apps: apps, snippets: snippets, links: links, scripts: scripts, shortcuts: shortcuts?.all ?? [], files: files, agenda: agenda,
                     setups: preferences.values.setups.filter { $0.id != preferences.values.activeSetup }, scenes: scenes(), late: late.found, copied: copied, running: { [self] in runningApps() }, outputs: outputs, away: { [self] in awayDevices() }, timers: timers(), pictures: pictures, notes: notes.hits(for: query),
                     keywords: Dictionary(preferences.values.searchHandles.filter { !$0.keyword.isEmpty }.map { ($0.id, $0.keyword) }) { first, _ in first }, usage: usage, options: options, hasCommands: perform != nil,
                     acting: acting,
                     place: preferences.values.place, now: now)
    }

    private func runningApps() -> [AppEntry] {
        if isDemo { return ["Mail", "Notes"].map { AppEntry(name: $0, path: "/System/Applications/\($0).app", version: nil) } }
        let found = running ?? effects.runningApps()
        running = found
        return found
    }

    private func awayDevices() -> [Device] {
        if isDemo { return [Device(id: "a00000000004", name: "Kitchen speaker", kind: .speaker, isConnected: false)] }
        guard away == nil, let devices else { return away ?? [] }
        away = []
        Task {
            away = await devices.away()
            refresh(keepingSelection: hasChosen)
        }
        return []
    }

    private func refresh(keepingSelection: Bool = false) {
        sections = key.isEmpty ? matcher.starting : matcher.sections(for: query)
        if let called {
            for place in sections.indices { sections[place].items.removeAll { $0.id == called.id } }
            sections = [QuickSection(title: "Your shortcut", items: [called])] + sections.filter { !$0.items.isEmpty }
        }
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

    func primaryTitle(_ item: QuickItem, pastes: Bool) -> String {
        if case .shortcut = item.content, isRunning(item) { return "Stop" }
        return onlyReveals(item) ? "Show in Finder" : item.primaryTitle(pastes: pastes)
    }
    func secondaryTitle(_ item: QuickItem, pastes: Bool) -> String? { onlyReveals(item) ? nil : item.secondaryTitle(pastes: pastes) }

    /// What the field shows: the words to look for, or the blank being filled in.
    var typed: String {
        get { filling?.text ?? query }
        set {
            // Opened again in the first moment of the fade, the view stays and nobody says so. Only an open panel has the keyboard.
            isLeaving = false
            guard filling != nil else { return query = newValue }
            failure = nil
            filling?.text = newValue
        }
    }

    func moveInFilling(by offset: Int) {
        failure = nil
        filling?.move(by: offset)
    }

    func previousBlank() {
        failure = nil
        filling?.back()
    }

    /// On to the next blank, or runs the result after the last one.
    func fill(secondary: Bool = false, paster: Paster) {
        guard var next = filling else { return }
        next.isSecondary = next.isSecondary || secondary
        let step = next.next()
        filling = next
        switch step {
        case .isMissing(let reason): failure = reason
        case .asks: failure = nil
        case .isDone where next.isKeyword: failure = setKeyword(next.text, of: next.item)
        case .isDone: run(next.item, secondary: next.isSecondary, filled: next.values, paster: paster)
        }
    }

    /// What was typed behind the keyword belongs in the first blank.
    private func known(_ item: QuickItem) -> [String: String] {
        guard case .link(let link, let query) = item.content, !query.isEmpty, let first = link.blanks.first else { return [:] }
        return [first.id: query]
    }

    private var source: Template.Source { Template.Source(date: now, clipboard: copy(before:)) }

    /// 0 is the clipboard itself, the others come from the history.
    private func copy(before place: Int) -> String? {
        if isDemo { return "Copied text" }
        guard place > 0 else { return effects.clipboard() }
        let copies = (clipboard?.items ?? []).filter { $0.kind != .image && $0.kind != .file }.sorted { $0.date > $1.date }
        return copies.indices.contains(place) && !copies[place].isTruncated ? copies[place].text : nil
    }

    /// `filled` are the answers once everything was asked.
    func run(_ item: QuickItem, secondary: Bool = false, filled: [String: String]? = nil, paster: Paster) {
        guard !isLeaving, !secondary || secondaryTitle(item, pastes: true) != nil else { return }
        let paster = closing(paster)
        if case .script(let script) = item.content, !secondary, !isDemo {
            if scriptRuns[item.id] != nil {
                select(item.id)
                return show(script, item)
            }
            // The second click of a double click, for one that was quick to end.
            if let lastStart, lastStart.id == item.id, lastStart.time.duration(to: .now) < confirmDelay { return }
            guard isCurrent(script) else { return }
        }
        if filled == nil, item.question != nil {
            // The second click of a double click is not an answer.
            guard let asked, asked.id == item.id else {
                // Command and a digit can run a row that is not chosen, and the question shows on the chosen one.
                select(item.id)
                return self.asked = (item.id, .now)
            }
            guard asked.time.duration(to: .now) > confirmDelay else { return }
        }
        // Return is often faster than a look at the list.
        if item.isGuess, item.question == nil, !hasChosen, filled == nil, typedAt.duration(to: .now) < confirmDelay {
            typedAt = .now
            return failure = "Not quite what you typed. Press Return again."
        }
        // Command and a digit can run a row whose address nobody has seen yet.
        if sendsCopy(item), !secondary, item.id != selectedID { return select(item.id) }
        if filled == nil, let next = QuickFilling(item, blanks(item), known: known(item), isSecondary: secondary) {
            return (filling, failure) = (next, nil)
        }
        if isDemo { return paster.dismiss() }
        if case .link = item.content, item.isFallback, filled == nil, item.id == selectedID, !hasChosen, !secondary, isLooking {
            return searchWeb(item, paster: paster)
        }
        let values = filled ?? known(item)
        switch item.content {
        case .app(let app) where !effects.exists(app.path):
            failure = "\(app.name) is no longer there."
            return rescan()
        case .file(let file) where !effects.exists(file.path):
            return failure = "\(file.name) is no longer there."
        case .link(let link, let query):
            guard let url = address(link, query, values) else { return failure = "The address of \(link.name) does not work. Check it in Settings." }
            guard !link.isFile || effects.exists(url.path(percentEncoded: false)) else { return failure = "\(url.lastPathComponent) is no longer there." }
            guard link.app == nil || appPath(link) != nil else { return failure = "\(link.app ?? "") is not on this Mac. Choose another app in Settings." }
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
        case .command(.ejectDisks): report("Ejecting. This can take a moment.", item.id, effects.ejectDisks)
        case .command(.connect(let device)): connect(device, item.id)
        case .command(.end(let program)): end(program, item.id)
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
        case .command(.open(let activity, let place)): leave { perform?(.open(activity, secondary ? place.other : place)) }
        case .command(let command): leave { perform?(command) }
        case .action(let action): leave { act?(action) }
        case .event(let event):
            paster.dismiss()
            event.joins != secondary ? agendaSource?.join(event.event) : agendaSource?.show(event.event)
        case .task(let task, _):
            paster.dismiss()
            agendaSource?.open(task)
        case .note(let note): leave { notes.open(note) }
        case .file(let file):
            paster.dismiss()
            secondary || effects.isRisky(file.path) ? effects.showInFinder(file.path) : effects.open(URL(fileURLWithPath: file.path))
        case .picture(let picture, _):
            if secondary { clipboard?.copy(picture, dismiss: paster.dismiss) } else { clipboard?.paste(picture, with: paster) }
        case .link(let link, let query):
            guard let url = address(link, query, values) else { return }
            let path = url.path(percentEncoded: false)
            if secondary, !link.isFile { return copy(url.absoluteString, paster) }
            paster.dismiss()
            if link.isFile, secondary || link.app == nil && effects.isRisky(path) { return effects.showInFinder(path) }
            if let app = appPath(link) { effects.openWith(url, app) } else { effects.open(url) }
        case .script(let script):
            if secondary || script.mode == .silent { paster.dismiss() }
            secondary ? effects.showInFinder(script.path) : start(script, item, values)
        case .shortcut(let shortcut):
            guard !isRunning(item) else { return shortcuts?.stop(shortcut) ?? () }
            paster.dismiss()
            shortcuts?.run(shortcut)
        case .snippet(let snippet):
            let (text, stepsBack) = snippet.expanded(values, from: source)
            if secondary { copy(text, paster) } else { paster.paste(stepsBack: stepsBack) { $0.setString(text, forType: .string) } }
        case .emoji(let emoji):
            if secondary { copy(emoji.text, paster) } else { paster.paste { $0.setString(emoji.text, forType: .string) } }
        case .answer(let answer):
            switch answer.use {
            case .nothing: break
            case .tryAgain: late.retry(query)
            case .download(let pair): leave { translator.download(pair) }
            case _ where secondary: paster.paste { QuickEffects.write(answer, on: $0) }
            case .copy: copy(answer.copy, paster)
            case .copyPrivately, .copyPicture:
                effects.copyAnswer(answer)
                paster.dismiss()
            }
        }
    }

    /// For files and notes, and for words that may still turn into a translation.
    private var isLooking: Bool { fileSearch.map { !$0.isCancelled } ?? false || late.isLooking || notes.isLooking }

    /// Return is often faster than Spotlight, and the name of a file is nobody's business on the web.
    /// When a file turns up it is chosen instead, and waits for a Return of its own. When the search takes long, a second Return decides.
    private func searchWeb(_ item: QuickItem, paster: Paster) {
        if let asked, asked.id == item.id {
            guard asked.time.duration(to: .now) > confirmDelay else { return }
            hasChosen = true
            return run(item, paster: paster)
        }
        guard webSearch == nil else { return }
        webSearch = Task {
            let end = ContinuousClock.now + fileWait
            while isLooking, !Task.isCancelled, .now < end { try? await Task.sleep(for: .milliseconds(10)) }
            guard !Task.isCancelled else { return }
            webSearch = nil
            guard selectedID == item.id else { return }
            guard !isLooking else { return asked = (item.id, .now) }
            hasChosen = true
            run(item, paster: paster)
        }
    }

    /// Notices that the panel closes. Search that is not open has nothing to protect: a shortcut can run it again and again.
    private func closing(_ paster: Paster) -> Paster {
        Paster(preferences: paster.preferences, front: paster.front, aim: paster.aim) { [self] in leave(paster.dismiss) }
    }

    private func leave(_ act: () -> Void) {
        isLeaving = isOpen
        act()
    }

    /// Chooses it and runs it at once, unless there is something to see first.
    func click(_ item: QuickItem, paster: Paster) {
        if !sendsCopy(item) { select(item.id) }
        run(item, paster: paster)
    }

    private func sendsCopy(_ item: QuickItem) -> Bool { if case .link(let link, _) = item.content { link.sendsCopy } else { false } }

    private func blanks(_ item: QuickItem) -> [Blank] {
        switch item.content {
        case .link(let link, _): link.isOnlyQuery ? [] : link.blanks
        case .snippet(let snippet): snippet.blanks
        case .script(let script): script.arguments.map(\.blank)
        default: []
        }
    }

    private func address(_ link: QuickLink, _ query: String, _ values: [String: String]) -> URL? {
        link.isOnlyQuery ? link.url(for: query) : link.url(values, from: source)
    }

    private func appPath(_ link: QuickLink) -> String? { link.app.flatMap { name in apps.first { $0.app.name == name }?.app.path } }

    // MARK: Scripts

    /// Somebody may have changed the file since the folder was read. Then it is shown as it is now, before it runs.
    private func isCurrent(_ script: SearchScript) -> Bool {
        let now = SearchScript(file: script.path)
        guard now != script else { return true }
        (filling, asked, outcome) = (nil, nil, nil)
        if let now {
            scripts = scripts.map { $0.path == now.path ? now : $0 }
            if called?.path == now.path { called = QuickItem(content: .script(now)) }
            refresh(keepingSelection: true)
        } else { loadScripts() }
        failure = now == nil ? "\(script.title) is no longer there." : "\(script.title) has changed. Press Return again."
        return false
    }

    private func start(_ script: SearchScript, _ item: QuickItem, _ values: [String: String]) {
        filling = nil
        (failure, outcome, lastStart) = (nil, nil, (item.id, .now))
        if isOpen { show(script, item) }
        // It ends by itself, whatever is on screen by then.
        scriptRuns[item.id] = Task { [run = effects.runScript, line = script.line(values)] in
            guard let output = await run(line), !Task.isCancelled else { return }
            finished(script, item, output)
        }
    }

    /// Its output, once there is some, or the result with what it says.
    private func show(_ script: SearchScript, _ item: QuickItem) { (output, pane) = (nil, script.mode == .full ? .output(item, 0) : .preview) }

    private func finished(_ script: SearchScript, _ item: QuickItem, _ output: ScriptOutput) {
        let works = output.status.succeeded, text = output.summary
        let isShown = isOpen && script.mode != .silent && shownID == item.id
        scriptRuns[item.id] = nil
        if isOpen, case .output(let shown, _) = pane, shown.id == item.id {
            self.output = output
        } else if isShown {
            (outcome, failure) = (works ? (item.id, text) : nil, works ? nil : text)
        } else { say("\(script.title): \(text)", works) }
    }

    private func stopScript() {
        guard let shownID else { return }
        scriptRuns.removeValue(forKey: shownID)?.cancel()
        outcome = (shownID, "Stopped")
    }

    func copyOutput(_ paster: Paster) {
        guard !isLeaving, let output else { return }
        if isDemo { return paster.dismiss() }
        copy(output.text, closing(paster))
    }

    func scrollOutput(from line: Int, by offset: Int) {
        guard case .output(let item, _) = pane, let output else { return }
        pane = .output(item, min(max(line + offset, 0), max(output.text.components(separatedBy: "\n").count - 1, 0)))
    }

    /// As if it had printed this, for renders.
    func showDemo(_ script: SearchScript, printing text: String?) {
        scripts = [script]
        query = script.title
        guard let text, let selected else { return }
        (output, pane) = (ScriptOutput(text: text, status: .exited(0)), .output(selected, 0))
    }

    /// Says that it works on it, then how it went.
    private func report(_ start: String, _ id: String, _ work: @escaping () async -> (text: String, isDone: Bool)) {
        guard outcome?.id != id || outcome?.text != start else { return }
        (failure, outcome) = (nil, (id, start))
        Task {
            let (text, isDone) = await work()
            // Somebody has moved on.
            guard outcome?.id == id else { return }
            if isDone { outcome = (id, text) } else { (failure, outcome) = (text, nil) }
        }
    }

    private func connect(_ device: Device, _ id: String) {
        guard let devices else { return }
        report("Connecting", id) { [self, wasOpen = isOpen] in
            let outcome = await devices.connect(device), isDone = outcome == .connected
            if wasOpen, !isOpen { say(isDone ? "Connected" : "Could not connect", isDone) }
            return (QuickDevices.text(device, outcome), isDone)
        }
    }

    private func end(_ program: PortProgram, _ id: String) {
        (failure, outcome) = (nil, (id, "Ending"))
        Task {
            let isOver = await effects.end(program)
            guard outcome?.id == id else { return }
            if isOver { outcome = (id, "It has ended. Port \(program.port) is free.") } else { (failure, outcome) = ("\(program.name) did not end. It may be asking you something.", nil) }
        }
    }

    func copyPath(_ item: QuickItem, paster: Paster) {
        guard !isLeaving, let path = item.path else { return }
        if isDemo { return paster.dismiss() }
        copy(path, closing(paster))
    }

    func copyFile(_ item: QuickItem, paster: Paster) {
        guard !isLeaving else { return }
        guard let path = item.path, effects.exists(path) else { return failure = "\(item.title) is no longer there." }
        if !isDemo { effects.copyFile(path) }
        closing(paster).dismiss()
    }

    func isRunning(_ app: AppEntry) -> Bool { runningApps().contains { $0.path == app.path } }

    func quit(_ app: AppEntry, reopens: Bool, paster: Paster) {
        guard !isLeaving else { return }
        closing(paster).dismiss()
        if !isDemo { effects.quit(app, reopens) }
    }

    // MARK: Keywords and shortcuts

    func keyword(of item: QuickItem) -> String {
        switch item.content {
        case .snippet(let snippet): snippet.keyword
        case .link(let link, _): link.keyword
        default: preferences.values.searchHandles[item.id]?.keyword ?? ""
        }
    }

    func shortcut(of action: HotKeyCenter.Action) -> HotKey? { preferences.values[shortcut: action] }

    /// The name, or what the web row waits for. In place of the name, because long words to look for leave no room behind it.
    func rowTitle(_ item: QuickItem) -> String { item.id == QuickItem.webID && item.id == selectedID && question != nil ? "Press Return again to search the web" : item.title }

    /// Shown behind the name, so people learn the shorter way.
    func detail(of item: QuickItem) -> String? {
        let handle = preferences.values.searchHandles.isEmpty ? nil : preferences.values.searchHandles[item.id]
        let parts = [item.detail, handle?.keyword, item.shortcutAction.flatMap(shortcut)?.label].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    func askForKeyword(_ item: QuickItem) { (filling, failure) = (QuickFilling(keywordOf: item, now: keyword(of: item)), nil) }

    /// Why it cannot be this one. nil once it is saved.
    private func setKeyword(_ text: String, of item: QuickItem) -> String? {
        let keyword = text.trimmingCharacters(in: .whitespaces)
        let others = snippets.map { QuickItem(content: .snippet($0)) }.map { ($0.id, $0.title, keyword: self.keyword(of: $0)) }
            + links.map { QuickItem(content: .link($0, query: "")) }.map { ($0.id, $0.title, keyword: self.keyword(of: $0)) }
            + preferences.values.searchHandles.map { ($0.id, $0.name, keyword: $0.keyword) }
        if !keyword.isEmpty, let other = others.first(where: { $0.0 != item.id && $0.keyword.lowercased() == keyword.lowercased() }) {
            return "\(keyword) already finds \(other.1)."
        }
        switch item.content {
        case .snippet(var snippet):
            snippet.keyword = keyword
            save(snippet)
        case .link(var link, _):
            link.keyword = keyword
            save(link)
        default: preferences.values.searchHandles.change(item.id, name: item.title) { $0.keyword = keyword }
        }
        filling = nil
        refresh(keepingSelection: true)
        return saveFailure
    }

    func stopRecording() { pane = .preview }

    /// Why these keys cannot be used. nil takes the old ones away.
    func record(_ key: HotKey?, for action: HotKeyCenter.Action, of item: QuickItem) -> ShortcutProblem? {
        if let key, let problem = ShortcutRules.problem(key, others: preferences.values.namedShortcuts(except: action), system: ShortcutRules.systemShortcuts(), isTaken: ShortcutRules.isTaken) { return problem }
        if case .result(let id) = action {
            preferences.values.searchHandles.change(id, name: item.title) { $0.shortcut = key }
        } else { preferences.values[shortcut: action] = key }
        stopRecording()
        return nil
    }

    enum ShortcutResult: Equatable { case done, asks, says(String) }

    /// Runs a result from any app. Search opens only when it has something to ask.
    func runShortcut(_ id: String, paster: Paster) -> ShortcutResult {
        guard let handle = preferences.values.searchHandles[id] else { return .done }
        (failure, outcome, asked) = (nil, nil, nil)
        guard let item = id.hasPrefix(QuickItem.scriptPrefix) ? script(handle) : matcher.item(id) ?? QuickItem(handle: handle) else {
            waiting = (handle.name, nil, "\(handle.name) is no longer there.")
            return .asks
        }
        if needsAnswer(item) {
            waiting = (item.title, item, nil)
            return .asks
        }
        if isRunning(item) {
            say("\(item.title) is still running", false)
            return .done
        }
        query = ""
        // A shortcut is meant, whatever the panel does. It does not bring a closing panel back.
        let wasLeaving = isLeaving
        isLeaving = false
        run(item, paster: paster)
        isLeaving = isLeaving || wasLeaving
        guard failure == nil else {
            waiting = (item.title, nil, failure)
            return .asks
        }
        return (outcome?.text).map { .says($0) } ?? .done
    }

    /// As it is now, and only from a folder that is still added.
    private func script(_ handle: QuickHandle) -> QuickItem? {
        guard let item = QuickItem(handle: handle), let path = item.path.map({ URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }) else { return nil }
        return options.scriptFolders.contains { path.hasPrefix(URL(fileURLWithPath: $0).resolvingSymlinksInPath().path + "/") } ? item : nil
    }

    private func needsAnswer(_ item: QuickItem) -> Bool {
        if item.question != nil || sendsCopy(item) { return true }
        if case .script(let script) = item.content, script.mode == .full || script.mode == .compact && isOpen { return true }
        return QuickFilling(item, blanks(item), isSecondary: false) != nil
    }

    /// The question of the result whose shortcut was pressed.
    func askWaiting() {
        guard let (title, item, problem) = waiting else { return }
        waiting = nil
        query = ""
        query = title
        failure = problem
        guard let item else { return }
        called = item
        refresh()
        select(item.id)
        if item.question != nil { return asked = (item.id, .now) }
        if let next = QuickFilling(item, blanks(item), isSecondary: false) { return filling = next }
        guard case .script(let script) = item.content else { return }
        if scriptRuns[item.id] == nil { start(script, item, [:]) } else { show(script, item) }
    }

    func hasUsed(_ item: QuickItem) -> Bool { usage.entries[item.id] != nil }

    func forget(_ item: QuickItem) {
        usage.forget(item.id)
        try? usageFile?.save(usage)
        refresh(keepingSelection: true)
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
    func preview(_ snippet: Snippet) -> String { snippet.expanded(shown(snippet.blanks), from: source).text }

    /// The address as it stands, with the blanks that were filled in.
    func preview(_ link: QuickLink, _ query: String = "") -> String { link.url(shown(link.blanks).merging(query.isEmpty ? [:] : link.blanks.first.map { [$0.id: query] } ?? [:]) { $1 }, from: source).map { link.isFile ? $0.path(percentEncoded: false) : $0.absoluteString.removingPercentEncoding ?? $0.absoluteString } ?? link.address }

    /// What is still open shows by its name.
    private func shown(_ blanks: [Blank]) -> [String: String] {
        Dictionary(blanks.map { ($0.id, filling?.shown($0) ?? $0.usual ?? "[\($0.title)]") }) { first, _ in first }
    }

    // MARK: Snippets

    func save(_ snippet: Snippet) {
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) { snippets[index] = snippet } else { snippets.append(snippet) }
        saveSnippets()
        if saveFailure == nil { snippetDrafts?.discard(snippet.id) }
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
        snippetDrafts?.discard(snippet.id)
    }

    private func saveSnippets() {
        store(snippets, in: snippetFile, as: "snippets")
        refresh()
    }

    func save(_ link: QuickLink) {
        if let index = links.firstIndex(where: { $0.id == link.id }) { links[index] = link } else { links.append(link) }
        if saveFailure == nil { linkDrafts?.discard(link.id) }
    }

    private func store<Value: Codable>(_ value: Value, in file: JSONFile<Value>?, as name: String) {
        do {
            try file?.save(value)
            saveFailure = nil
        } catch { saveFailure = "Could not save your \(name). \(error.localizedDescription)" }
    }
}
