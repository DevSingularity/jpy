import Foundation

struct AppCandidate: Sendable {
    let app: AppEntry
    let text: SearchText

    init(_ app: AppEntry) {
        self.app = app
        text = SearchText(app.name)
    }
}

/// Turns what was typed into ranked groups. No I/O.
struct QuickMatcher {
    var apps: [AppCandidate]
    var snippets: [Snippet]
    var links: [QuickLink]
    var scripts: [SearchScript] = []
    var shortcuts: [AppleShortcut] = []
    /// What Spotlight has found so far.
    var files: [FileCandidate]
    var agenda = QuickAgenda()
    /// The ones to switch to, so without the one in use.
    var setups: [Setup] = []
    /// Scenes of Windows, and Undo while there is something to undo.
    var scenes: [QuickCommand] = []
    /// What took a moment to find out.
    var late: LateAnswer?
    /// What to do with the last copy, before anything is typed.
    var copied: QuickItem?
    var running: () -> [AppEntry] = { [] }
    /// Where sound can go instead.
    var outputs: [OutputDevice] = []
    /// Headphones and speakers to connect, asked for only when somebody types "connect".
    var away: () -> [Device] = { [] }
    var timers = QuickTimers()
    /// Copied images with words in them, newest first.
    var pictures: [ClipboardItem] = []
    /// With the words in the title first.
    var notes: [NoteHit] = []
    /// The keyword people gave to a result, by its identifier.
    var keywords: [String: String] = [:]
    var usage: QuickUsage
    var options: QuickOptions
    var hasCommands: Bool
    /// Components whose typed actions can run.
    var acting: Set<ActivityID>
    var place: (ActivityID) -> ComponentPlace
    var now: Date

    private typealias Match = (item: QuickItem, score: Double)
    private typealias Group = (section: QuickSection, best: Double)

    /// With the place each component opens in now.
    private var commands: [(item: QuickItem, title: SearchText, aliases: [SearchText])] {
        guard hasCommands else { return [] }
        return Self.commands.map { command in
            guard let activity = command.item.component else { return command }
            return (QuickItem(content: .command(.open(activity, place(activity)))), command.title, command.aliases)
        } + setups.map { Self.entry(.setup($0.id, name: $0.name)) } + scenes.map(Self.entry) + outputs.map { Self.entry(.output($0)) }
    }

    private static let commands = QuickCommand.all.map(entry)

    private static func entry(_ command: QuickCommand) -> (item: QuickItem, title: SearchText, aliases: [SearchText]) {
        (QuickItem(content: .command(command)), SearchText(command.title), command.aliases.map(SearchText.init))
    }

    func shows(_ kind: QuickKind) -> Bool { !options.hidden.contains(kind) }

    // MARK: Before typing

    /// The launcher: every component, the last used first.
    private var launcher: QuickSection {
        let all = commands.map(\.item).filter { $0.component != nil }
        let used = options.showsRecent ? usage.recent(QuickUsage.limit).compactMap { id in all.first { $0.id == id } } : []
        return QuickSection(title: "Components", items: used + all.filter { !used.contains($0) }, isGrid: true)
    }

    var starting: [QuickSection] {
        let known = options.showsRecent ? Dictionary(everything.map { ($0.id, $0) }) { first, _ in first } : [:]
        let used = usage.recent(40).compactMap { known[$0] ?? recentFile($0) }
        if listsCommands {
            // What fits under the grid without scrolling.
            let recent = Array(used.filter { $0.component == nil }.prefix(copied == nil ? 2 : 1))
            return [launcher] + offered + (recent.isEmpty ? [] : [QuickSection(title: "Recent", items: recent)])
        }
        let recent = used.prefix(4)
        let useful: [QuickItem] = (shows(.snippets) ? snippets : []).prefix(2).map { .init(content: .snippet($0)) }
        let rest = useful.filter { !recent.contains($0) }.prefix(recent.isEmpty ? 7 : 4)
        return [QuickSection(title: "Recent", items: Array(recent)), QuickSection(title: "Useful", items: Array(rest))].filter { !$0.items.isEmpty } + offered
    }

    /// Never first, so Return keeps doing what it always does.
    private var offered: [QuickSection] { copied.map { [QuickSection(title: "Just copied", items: [$0])] } ?? [] }

    private var listsCommands: Bool { hasCommands && shows(.commands) }

    private var everything: [QuickItem] {
        // One list at a time, because older compilers give up on all of them in one expression.
        var items: [QuickItem] = []
        if shows(.apps) { items += apps.map { QuickItem(content: .app($0.app)) } }
        if listsCommands { items += commands.map(\.item) }
        if shows(.snippets) { items += snippets.map { QuickItem(content: .snippet($0)) } }
        if shows(.links) { items += links.map { QuickItem(content: .link($0, query: "")) } }
        if shows(.scripts) { items += scripts.map { QuickItem(content: .script($0)) } }
        if shows(.shortcuts) { items += shortcuts.map { QuickItem(content: .shortcut($0)) } }
        return items
    }

    /// Only the path is remembered, which is all it takes to show a file again.
    private func recentFile(_ id: String) -> QuickItem? {
        options.showsRecent && shows(.files) ? file(id) : nil
    }

    private func file(_ id: String) -> QuickItem? {
        guard id.hasPrefix(QuickItem.filePrefix) else { return nil }
        let path = String(id.dropFirst(QuickItem.filePrefix.count))
        return .init(content: .file(FileEntry(path: path, isFolder: (path as NSString).pathExtension.isEmpty)))
    }

    /// Whatever the lists hide, for a shortcut that was recorded earlier.
    func item(_ id: String) -> QuickItem? {
        var all = self
        (all.options.hidden, all.hasCommands) = ([], true)
        return all.everything.first { $0.id == id }
    }

    // MARK: While typing

    func sections(for query: String) -> [QuickSection] {
        let text = query.trimmingCharacters(in: .whitespaces)
        if let wanted = Emoji.query(in: text) { return emoji(wanted) + (snippetGroup(text).map { [$0] } ?? []) }
        let search = search(text)
        let shown = options.order.filter(shows), found = shown.map { group($0, search) }
        // Files arrive late and match loosely, so they do not count.
        let isFound = zip(shown, found).contains { $1 != nil && ![.files, .pictures, .notes].contains($0) }
        var groups = found.compactMap { $0 }
        let guesses = isFound ? [] : zip(shown, found).compactMap { $1 == nil ? guess($0, search) : nil }
        // With a good answer above them, files are an aside.
        if groups.contains(where: { $0.best > 0.85 }), let files = groups.firstIndex(where: { $0.section.title == QuickKind.files.title }) {
            groups[files].section.items = Array(groups[files].section.items.prefix(3))
        }
        // What really matches always stands above what was probably meant.
        let sections = [groups, guesses].flatMap { options.keepsOrder ? $0 : $0.sorted { $0.best > $1.best } }.map(\.section)
        let aside = shows(.answers) && late?.isAside == true ? [QuickSection(title: "Answer", items: late?.items ?? [])] : []
        return sections + (sections.isEmpty ? fallback(text) : webSearch(text, unless: sections)) + aside
    }

    /// Snippet keywords can start with ":" too.
    private func snippetGroup(_ text: String) -> QuickSection? {
        shows(.snippets) && text.count > 1 ? group(.snippets, search(text))?.section : nil
    }

    private func emoji(_ query: String) -> [QuickSection] {
        let recent = options.showsRecent ? usage.recent(QuickUsage.limit).filter { $0.hasPrefix(QuickItem.emojiPrefix) }.map { String($0.dropFirst(QuickItem.emojiPrefix.count)) } : []
        let found = EmojiIndex.shared.matches(query, recent: recent, limit: 30) { usage.boost(QuickItem.emojiPrefix + $0.text, query: Emoji.trigger + query, at: now) }
        return found.isEmpty ? [] : [QuickSection(title: "Emoji and symbols", items: found.map { .init(content: .emoji($0)) })]
    }

    private struct Search {
        let text: String
        let key: String
        let wanted: SearchText
        /// Results whose keyword begins like this. Nearly always none.
        let named: [String: Double]
        /// Looks for what was probably meant.
        var allowsMistakes = false

        var tolerant: Search {
            var copy = self
            copy.allowsMistakes = true
            return copy
        }

        func score(_ text: SearchText) -> Double? { allowsMistakes ? text.mistakenScore(wanted) : text.score(wanted) }
    }

    private func search(_ text: String) -> Search {
        let key = text.lowercased()
        // Longer than any name. Every name is compared with all of it, which a pasted page would make slow.
        return Search(text: text, key: key, wanted: SearchText(String(text.prefix(200))), named: keywords.compactMapValues { Self.score(keyword: $0, key) })
    }

    private func group(_ kind: QuickKind, _ search: Search) -> Group? {
        switch kind {
        // An answer is exact, so it beats any match.
        case .answers: answerGroup(search.text)
        case .apps: ranked(kind, apps.map { (.init(content: .app($0.app)), search.score($0.text)) }, search, limit: 8)
        case .commands: ranked(kind, commandMatches(search), search, limit: 6)
        case .snippets: ranked(kind, snippets.map { (.init(content: .snippet($0)), Self.best($0.name, $0.keyword, search)) }, search, limit: 5)
        case .links: ranked(kind, links.map { link in
            // A keyword with something after it can only mean the link.
            if link.takesQuery, let query = link.query(in: search.text) { return (.init(content: .link(link, query: query)), 1.6) }
            return (.init(content: .link(link, query: "")), Self.best(link.name, link.keyword, search))
        }, search, limit: 4)
        case .scripts: ranked(kind, scripts.map { (.init(content: .script($0)), search.score(SearchText($0.title))) }, search, limit: 5)
        // Below an app of the same name, because opening one does less.
        case .shortcuts: ranked(kind, shortcuts.map { (.init(content: .shortcut($0)), search.score(SearchText($0.name)).map { $0 - 0.01 }) }, search, limit: 5)
        case .agenda: ranked(kind, agendaMatches(search), search, limit: 5)
        case .files: fileGroup(search)
        // Below an app of that name, and words in a text below nearly everything.
        case .notes: ranked(kind, notes.enumerated().map { (.init(content: .note($1)), ($1.line.isEmpty ? 0.8 : 0.46) - Double($0) / 1000) }, search, limit: 4)
        case .pictures: ranked(kind, pictureMatches(search), search, limit: 3)
        }
    }

    private func answerGroup(_ text: String) -> Group? {
        if let answer = answer(to: text) { return (QuickSection(title: "Answer", items: [.init(content: .answer(answer))]), .infinity) }
        guard let late, !late.isAside else { return nil }
        // Somebody's own keyword means their link.
        let isOwn = links.contains { $0.takesQuery && $0.query(in: text) != nil }
        return (QuickSection(title: "Answer", items: late.items), late.isLoose || isOwn ? 0.01 : .infinity)
    }

    private func guess(_ kind: QuickKind, _ search: Search) -> Group? {
        guard var found = group(kind, search.tolerant) else { return nil }
        for place in found.section.items.indices { found.section.items[place].isGuess = true }
        return found
    }

    private func ranked(_ kind: QuickKind, _ matches: [(QuickItem, Double?)], _ search: Search, limit: Int) -> Group? {
        let found: [Match] = matches.compactMap { item, score in
            // Built only when somebody may have named it.
            let named = search.named.isEmpty ? nil : search.named[item.id]
            return [score, named].compactMap { $0 }.max().map { (item, $0 + usage.boost(item.id, query: search.key, at: now)) }
        }
        // The sort is not stable, so the title settles ties.
        let sorted = found.sorted { $0.score == $1.score ? $0.item.title < $1.item.title : $0.score > $1.score }.prefix(limit)
        return sorted.first.map { (QuickSection(title: kind.title, items: sorted.map(\.item)), $0.score) }
    }

    /// Typing a keyword exactly wins.
    private static func best(_ name: String, _ keyword: String, _ search: Search) -> Double? {
        [search.score(SearchText(name)), score(keyword: keyword, search.key)].compactMap { $0 }.max()
    }

    private static func score(keyword: String, _ key: String) -> Double? {
        guard !keyword.isEmpty, !key.isEmpty, keyword.lowercased().hasPrefix(key) else { return nil }
        return keyword.count == key.count ? 1.5 : 0.95
    }

    private func commandMatches(_ search: Search) -> [(QuickItem, Double?)] {
        let actions = QuickAction.parse(search.text, now: now).filter { acting.contains($0.activity) }.map(timers.meant) ?? []
        let quitting: [(QuickItem, Double?)] = !hasCommands ? [] : QuickCommand.forApps(search.key, running).map { command, app, rest in
            (.init(content: .command(command)), rest.isEmpty ? 1.2 : SearchText(app.name).score(SearchText(rest)).map { $0 + 1 })
        }
        let connecting: [(QuickItem, Double?)] = !hasCommands ? [] : QuickDevices.wanted(search.key).map { wanted in
            away().map { (.init(content: .command(.connect($0))), QuickDevices.score($0, wanted)) }
        } ?? []
        let level: [(QuickItem, Double?)] = hasCommands ? VolumeChange(typed: search.text).map { [(.init(content: .command(.volume($0))), 1.4)] } ?? [] : []
        // In the order given, as far as habits do not know better.
        let typed: [(QuickItem, Double?)] = actions.enumerated().map { (.init(content: .action($1)), 1.4 - Double($0) / 1000) }
        return typed + level + quitting + connecting + commands.map { command in
            // "Report" alone is far more often a file than a bug.
            if command.item.content == .command(.feedback), "report".hasPrefix(search.key) { return (command.item, nil) }
            // Loose matches on words the row does not show would look like mistakes.
            let alias = command.aliases.compactMap(search.score).filter { $0 >= 0.5 || search.allowsMistakes }.max().map { $0 * 0.92 }
            return (command.item, [search.score(command.title), alias].compactMap { $0 }.max())
        }
    }

    private func agendaMatches(_ search: Search) -> [(QuickItem, Double?)] {
        agenda.events.map { entry in
            let event = QuickEvent(entry.event, at: now)
            let score = [search.score(entry.title), event.joins ? search.score(entry.joining) : nil].compactMap { $0 }.max()
            // What is over is only there to look back at.
            return (.init(content: .event(event)), score.map { entry.event.end < now ? $0 - 0.2 : $0 })
        } + agenda.tasks.map { task in
            (.init(content: .task(task.item, due: task.item.due?.label(at: now, calendar: .current))), search.score(task.title))
        }
    }

    /// Files arrive last, so they stay below any good match instead of pushing it away.
    private func fileGroup(_ search: Search) -> Group? {
        let named = search.named.keys.filter { $0.hasPrefix(QuickItem.filePrefix) }
        guard Self.fileWords(search.text) != nil || !named.isEmpty else { return nil }
        // Found by its keyword before Spotlight says anything.
        let known: [(QuickItem, Double?)] = named.compactMap(file).map { ($0, nil) }
        let matches: [(QuickItem, Double?)] = files.map { found in
            let days = found.file.lastUsed.map { max(0, now.timeIntervalSince($0)) / 86_400 }
            return (.init(content: .file(found.file)), found.text.score(search.wanted).map { $0 + (days.map { 0.1 + 0.3 * exp(-$0 / 30) } ?? 0) - (found.isLikelyBuilt ? 0.4 : 0) })
        }
        return ranked(.files, known + matches.filter { item, _ in !known.contains { $0.0.id == item.id } }, search, limit: 6).map { ($0.section, $0.best > 1.4 && !named.isEmpty ? $0.best : min($0.best, 1) * 0.5) }
    }

    /// Every word has to begin a word in the image. Below files, because a name is the better match.
    private func pictureMatches(_ search: Search) -> [(QuickItem, Double?)] {
        let words = search.text.split(separator: " ").map { ClipboardRanking.fold(String($0)) }
        guard let longest = words.max(by: { $0.count < $1.count }), longest.count > 2 else { return [] }
        func has(_ word: [UInt8], _ text: [UInt8]) -> Bool { ClipboardRanking.quality(of: word, in: text) > 1 }
        return pictures.lazy.filter { item in words.allSatisfy { has($0, item.searchText) } }.prefix(3).enumerated().map { place, item in
            let line = item.found?.split(whereSeparator: \.isNewline).first { has(longest, ClipboardRanking.fold(String($0))) }
            return (.init(content: .picture(item, line: item.name ?? line.map { $0.trimmingCharacters(in: .whitespaces) } ?? item.title)), 0.45 - Double(place) / 1000)
        }
    }

    /// What to ask Spotlight. nil when a file name is not a likely meaning.
    static func fileWords(_ text: String) -> [String]? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard text.count > 1, Emoji.query(in: text) == nil, !Calculator.isSum(text) else { return nil }
        // The index keeps words apart where names have dots and dashes.
        let words = text.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        return words.isEmpty ? nil : words
    }

    /// When nothing matches, what was typed can still go somewhere.
    private func fallback(_ text: String) -> [QuickSection] {
        guard text.count > 1, !Calculator.isSum(text) else { return [] }
        let adding = shows(.commands) ? [QuickAction.task(text), .note(text)].filter { acting.contains($0.activity) } : []
        let items = webSearch(text, unless: []).flatMap(\.items) + adding.map { QuickItem(content: .action($0), isFallback: true) }
        return items.isEmpty ? [] : [QuickSection(title: "Use what you typed", items: items)]
    }

    /// The last row, so a search never ends in nothing.
    private func webSearch(_ text: String, unless sections: [QuickSection]) -> [QuickSection] {
        guard shows(.links), text.count > 1, !Calculator.isSum(text), let link = links.first(where: \.isSearch) else { return [] }
        let item = QuickItem(content: .link(link, query: text), isFallback: true)
        let isThere = sections.flatMap(\.items).contains { if case .link(let other, let query) = $0.content { other == link && !query.isEmpty } else { false } }
        return isThere ? [] : [QuickSection(title: "Web", items: [item])]
    }

    func answer(to text: String) -> QuickAnswer? {
        let key = text.lowercased()
        if Calculator.looksLikeASum(key) {
            guard case .success(let value) = Calculator.evaluate(key) else { return nil }
            return QuickAnswer(symbol: "equal", question: text.trimmingCharacters(in: CharacterSet(charactersIn: " =")),
                               result: Calculator.format(value), copy: Calculator.format(value, grouping: false))
        }
        return UnitConversion.answer(key) ?? TimeAnswer(now: now).answer(key)
    }
}

private extension Optional {
    func filter(_ isIncluded: (Wrapped) -> Bool) -> Wrapped? { flatMap { isIncluded($0) ? $0 : nil } }
}
