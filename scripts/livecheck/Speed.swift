import AppKit
import SwiftUI
@testable import JPYKit

// MARK: How long people wait

/// What the main thread did. Milliseconds of its own time leave out other apps, but still grow by half when a busy Mac slows its cores.
/// Instructions do not: the same work counts the same within one percent.
struct Work: Comparable {
    var ms = 0.0
    /// In millions. Zero where macOS does not count them, such as on a virtual Mac.
    var instructions = 0.0

    static var now: Work { Work(ms: Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6, instructions: Double(counted()) / 1e6) }
    static func - (left: Work, right: Work) -> Work { Work(ms: left.ms - right.ms, instructions: left.instructions - right.instructions) }
    static func + (left: Work, right: Work) -> Work { Work(ms: left.ms + right.ms, instructions: left.instructions + right.instructions) }
    static func < (left: Work, right: Work) -> Bool { left.instructions == right.instructions ? left.ms < right.ms : left.instructions < right.instructions }

    private typealias Counts = @convention(c) (Int32, UnsafeMutableRawPointer, Int) -> Int32
    private static let counts = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "thread_selfcounts").map { unsafeBitCast($0, to: Counts.self) }
    private static func counted() -> UInt64 {
        var both: (instructions: UInt64, cycles: UInt64) = (0, 0)
        return counts?(1, &both, 16) == 0 ? both.instructions : 0
    }
}

/// Printed as "name | ms | millions of instructions", so a script can compare two builds.
private func report(_ name: String, _ work: Work) { print(String(format: "%@ | %.2f ms | %.2f M", name, work.ms, work.instructions)) }
private func report(_ name: String, _ value: Double, _ unit: String) { print(String(format: "%@ | %.2f %@", name, value, unit)) }

private func middle<Value: Comparable>(_ values: [Value]) -> Value { values.sorted()[values.count / 2] }

/// Everything the main thread does from an event until it rests, split into the passes that each make one frame.
@MainActor
final class Frames {
    private var passes: [Work] = []
    private var start = Work()
    private var isOn = false

    init() {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, Int.max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                guard let self, self.isOn else { return }
                if activity == .afterWaiting { self.start = .now } else { self.end() }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func end() {
        passes.append(.now - start)
        start = .now
    }

    func measure(for seconds: Double, _ check: Check, _ event: () async -> Void) async -> Frames.Result {
        (passes, start, isOn) = ([], .now, true)
        await event()
        await check.wait(seconds)
        isOn = false
        return Result(passes: passes)
    }

    struct Result {
        var passes: [Work]
        /// The one the event itself is in. Until it is over nothing changes on screen.
        var first: Work { passes.first ?? Work() }
        var longest: Work { passes.max() ?? Work() }
        var total: Work { passes.reduce(Work(), +) }
        /// Frames that would have come late, each counted by how many it holds up.
        func late(at hertz: Double) -> Int { passes.reduce(0) { $0 + Int($1.ms / (1000 / hertz)) } }
    }
}

/// Which layers are drawn while something moves. Moving a layer is free. Drawing it again makes the main thread wait for the window server, which no count of its work shows.
@MainActor
enum Redraws {
    private static var drawn: [String: (times: Int, seconds: Double)] = [:]
    private static var isWatching = false

    /// "views it belongs to, how often, waited for", most often first.
    static func during(_ act: () async -> Void) async -> [(view: String, times: Int, ms: Double)] {
        if !isWatching { watch() }
        drawn = [:]
        await act()
        return drawn.map { ($0.key, $0.value.times, $0.value.seconds * 1000) }.sorted { $0.1 > $1.1 }
    }

    private static func watch() {
        isWatching = true
        let method = class_getInstanceMethod(CALayer.self, #selector(CALayer.display))!
        typealias Display = @convention(c) (CALayer, Selector) -> Void
        let display = unsafeBitCast(method_getImplementation(method), to: Display.self)
        let counted: @convention(block) (CALayer) -> Void = { layer in
            let start = CACurrentMediaTime()
            display(layer, #selector(CALayer.display))
            guard Thread.isMainThread else { return }
            MainActor.assumeIsolated {
                let view = [layer.delegate, layer.superlayer?.delegate].compactMap { $0 }.map { String(describing: type(of: $0)) }.joined(separator: " in ")
                let was = drawn[view] ?? (0, 0)
                drawn[view] = (was.times + 1, was.seconds + CACurrentMediaTime() - start)
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(counted))
    }
}

/// Names as they are on a Mac with much on it, always the same.
struct ManyFiles: FileFinder {
    /// What Spotlight found, and in how long, is measured elsewhere. This one only has to answer at once.
    private static let names = all.map { $0.name.utf8.map { $0 } }
    static let words = ["report", "invoice", "budget", "notes", "meeting", "design", "photo", "contract", "draft", "summary", "index", "readme", "main", "plan", "receipt", "letter"]
    static let all: [FileEntry] = (0..<200_000).map { number in
        FileEntry(path: "/Users/sam/Documents/Project \(number % 997)/\(words[number % 16])-\(words[(number / 16) % 16]) \(number).\(["pdf", "md", "swift", "png", "key"][number % 5])",
                  lastUsed: number % 7 == 0 ? Date(timeIntervalSinceNow: -Double(number)) : nil)
    }

    func files(named wanted: [String], opened: Bool) async -> [FileEntry] {
        try? await Task.sleep(for: .milliseconds(30))
        guard let first = wanted.first?.lowercased().utf8.map({ $0 }) else { return [] }
        return Array(Self.all.indices.lazy.filter { (!opened || $0 % 7 == 0) && Self.names[$0].starts(with: first) }.prefix(300).map { Self.all[$0] })
    }
}

@MainActor
private func manyCopies(_ count: Int) -> [ClipboardItem] {
    let sources = [("com.apple.mail", "Mail"), ("com.apple.Safari", "Safari"), ("com.apple.Notes", "Notes"), ("com.apple.Terminal", "Terminal")].map { ClipboardSource(bundleID: $0.0, name: $0.1) }
    return (0..<count).map { number in
        let kind: ClipboardItem.Kind = number % 9 == 0 ? .link : .text
        let text = kind == .link ? "https://www.example.com/articles/\(number)/how-to-\(ManyFiles.words[number % 16])"
            : "Copy number \(number), about the \(ManyFiles.words[number % 16]) of the day, with a sentence as long as most things people copy.\(number % 40 == 0 ? String(repeating: " And a longer part for some of them.", count: 60) : "")"
        var item = ClipboardItem(id: String(format: "%064d", number), kind: kind, text: text, source: sources[number % 4], date: Date() - Double(number) * 200)
        (item.bytes, item.words) = (text.utf8.count, 20)
        return item
    }
}

extension Check {
    /// Hover, click, swipe and shortcut, then closing, turning pages and scrolling.
    func speedOfTheNotch(rounds: Int = 9) async {
        fill()
        pretendKeyboard()
        controller.start()
        await wait(3)
        let frames = Frames()
        let ways: [(String, () async -> Void)] = [
            ("click", { [self] in controller.openShown(on: laptop, at: CGPoint(x: Self.laptop.axis, y: 940)) }),
            ("shortcut to Search", { [self] in controller.toggle(.quick) }),
            ("shortcut to Clipboard", { [self] in controller.toggle(.clipboard) }),
        ]
        for (name, act) in ways {
            var opened: [Frames.Result] = [], closed: [Frames.Result] = []
            for _ in 0..<rounds {
                pointer = CGPoint(x: Self.laptop.axis, y: 900)
                opened.append(await frames.measure(for: 0.6, self, act))
                closed.append(await frames.measure(for: 0.6, self) { controller.close() })
            }
            show("open by \(name)", opened)
            show("close after \(name)", closed)
        }
        await open()
        var turns: [Frames.Result] = []
        for round in 0..<rounds * 2 { turns.append(await frames.measure(for: 0.3, self) { services.select(page: (round + 1) % services.preferences.values.pages.count) }) }
        show("turn a page", turns)
        for activity in ActivityID.allCases {
            var shown: [Frames.Result] = []
            for _ in 0..<3 {
                services.state.solo = .timer
                await wait(0.15)
                shown.append(await frames.measure(for: 0.25, self) { services.state.solo = activity })
            }
            if activity != .timer { show("show \(activity.title)", shown) }
        }
    }

    /// Every frame of opening, closing and turning, for each component on a page of its own. The first frame makes the page, the others only move it.
    func speedOfTheMotion(rounds: Int = 2) async {
        fill()
        pretendKeyboard()
        controller.start()
        await wait(2)
        let frames = Frames()
        var opened: [Frames.Result] = [], closed: [Frames.Result] = [], turned: [Frames.Result] = []
        for activity in ActivityID.allCases {
            var (opens, closes, turns): ([Frames.Result], [Frames.Result], [Frames.Result]) = ([], [], [])
            services.preferences.values.pages = [Page(left: activity), Page(left: activity == .timer ? .notes : .timer)]
            services.state.pageIndex = 0
            await wait(0.2)
            for round in 0..<rounds {
                pointer = CGPoint(x: Self.laptop.axis, y: 900)
                opens.append(await frames.measure(for: 0.5, self) { controller.openShown(on: laptop) })
                if round == 0 {
                    await wait(0.5)
                    let rest = await frames.measure(for: 1, self) {}
                    report("a second of rest on \(activity.title), \(rest.passes.filter { $0.instructions > 2 }.count) redraws", rest.total)
                }
                services.select(page: 1)
                await wait(0.35)
                turns.append(await frames.measure(for: 0.35, self) { services.select(page: 0) })
                closes.append(await frames.measure(for: 0.6, self) { controller.close() })
            }
            for (way, drawn) in [("opening", await Redraws.during { controller.openShown(on: laptop); await wait(0.6) }), ("closing", await Redraws.during { controller.close(); await wait(0.6) })] {
                for again in drawn where again.times > 10 && !again.view.hasPrefix("_SwiftUI") { print("  drawn again while \(way) \(activity.title): \(again.view) \(again.times) times, waited \(Int(again.ms)) ms") }
            }
            for (name, results) in [("open", opens), ("close", closes), ("turn", turns)] {
                let best = results.min { $0.total < $1.total }!, moving = Array(best.passes.dropFirst())
                print(String(format: "%@ %@ | first %.1f ms, %.0f M | then %d frames, middle %.1f ms, longest %.1f ms, %.0f M | late %d at 120 Hz, %d at 60 Hz", name, activity.title, best.first.ms, best.first.instructions,
                             moving.count, middle(moving).ms, (moving.max() ?? Work()).ms, (moving.max() ?? Work()).instructions, best.late(at: 120), best.late(at: 60)))
            }
            (opened, closed, turned) = (opened + opens, closed + closes, turned + turns)
        }
        services.preferences.values.pages = [Page(left: .calendar, right: .weather), Page(left: .timer, right: .system)]
        services.state.pageIndex = 0
        for (name, act) in [("a page", { [self] in controller.openShown(on: laptop) }), ("Search", { [self] in controller.toggle(.quick) }), ("the clipboard history", { [self] in controller.toggle(.clipboard) })] {
            for _ in 0..<2 {
                let opening = await Redraws.during { act(); await wait(0.6) }
                // As people leave it: with what they typed still there.
                (services.quick.query, services.clipboard.finder.query) = ("re", "re")
                await wait(0.4)
                let closing = await Redraws.during { controller.close(); await wait(0.8) }
                for (way, all) in [("opening", opening), ("closing", closing)] {
                    print("layers drawn \(way) \(name): \(all.reduce(0) { $0 + $1.times }) in \(Int(all.reduce(0) { $0 + $1.ms })) ms, most often", all.prefix(3).map { "\($0.times) \($0.view) \(Int($0.ms)) ms" })
                }
            }
        }
        show("open any page", opened)
        show("close any page", closed)
        show("turn to any page", turned)
    }

    private func show(_ name: String, _ results: [Frames.Result]) {
        report("\(name), first frame", middle(results.map(\.first)))
        report("\(name), longest pass", middle(results.map(\.longest)))
        report("\(name), all work", middle(results.map(\.total)))
        report("\(name), passes", middle(results.map { Double($0.passes.count) }), "passes")
        report("\(name), late at 120 Hz", middle(results.map { Double($0.late(at: 120)) }), "frames")
        report("\(name), late at 60 Hz", middle(results.map { Double($0.late(at: 60)) }), "frames")
    }

    /// What it takes to make each screen and draw it once. The same every time, so this is what the budgets count.
    /// With a name after the mode only that screen, for as long as it takes to look into it with `sample`.
    func speedOfTheViews() async {
        fill()
        let only = arguments.count > 3 ? arguments[3] : nil, rounds = only == nil ? 5 : 100
        func cost(_ name: String, _ size: CGSize, _ view: () -> some View) async {
            guard only == nil || only == name else { return }
            var made: [Work] = []
            for _ in 0..<rounds {
                let start = Work.now
                let host = NSHostingView(rootView: view().environment(\.colorScheme, .dark).foregroundStyle(Theme.primary))
                host.frame = CGRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: picture)
                made.append(.now - start)
                await wait(0.01)
            }
            report(name, middle(made))
        }
        let whole = CGSize(width: Theme.fullWidth, height: Theme.contentHeight), half = CGSize(width: Theme.halfWidth, height: Theme.contentHeight),
            tall = CGSize(width: Theme.fullWidth, height: Theme.tallContentHeight), paster = Paster(preferences: services.preferences, dismiss: {})
        await cost("nothing", whole) { Color.clear }
        for activity in ActivityID.allCases {
            await cost("\(activity.title), whole page", whole) { services.view(for: activity, size: .full) }
            if activity != .agents { await cost("\(activity.title), half", half) { services.view(for: activity, size: .half) } }
        }
        await cost("Search", tall) { QuickView(model: services.quick, paster: paster) }
        if only == nil || only == "first letter" {
            let (quick, host, window) = await fullSearch()
            var first: [Work] = []
            for _ in 0..<rounds * 2 {
                let start = Work.now
                quick.query = "r"
                host.layoutSubtreeIfNeeded()
                first.append(.now - start)
                quick.query = ""
                host.layoutSubtreeIfNeeded()
                await wait(0.01)
            }
            report("the first letter in Search", middle(first))
            withExtendedLifetime(window) {}
        }
        await cost("Clipboard history", tall) { ClipboardBrowser(model: services.clipboard, paster: paster) }
        await cost("the whole panel", CGSize(width: Theme.panelWidth, height: 210)) { PanelView(services: services, metrics: .sample, openSettings: { _ in }, close: {}, isRehearsal: true) }
    }

    /// 200,000 files, 500 apps and 20,000 copies.
    func speedOfSearch(rounds: Int = 5) async {
        _ = await ManyFiles().files(named: ["zz"], opened: false)
        fill()
        let copies = manyCopies(20_000), store = ClipboardStore(folder: ClipboardStore.standardFolder)
        store.save(copies.map { ClipboardEntry(item: $0, payload: ClipboardPayload(text: $0.text)) })
        store.finish()

        // The history as it is at launch, from the disk.
        let board = NSPasteboard.withUniqueName(), model = ClipboardModel(preferences: services.preferences, pasteboard: board)
        let frames = Frames()
        let loading = await frames.measure(for: 0.1, self) { model.start(); await model.loaded() }
        report("load 20,000 copies, longest pass", loading.longest)
        report("load 20,000 copies, all main thread work", loading.total)

        func time(_ work: () -> Void) -> Work { let start = Work.now; work(); return .now - start }
        func median(_ name: String, _ work: () -> Void) { report(name, middle((0..<rounds).map { _ in time(work) })) }
        var number = 0
        median("keep one more copy") {
            number += 1
            board.clearContents()
            board.setString("A new copy \(number)", forType: .string)
            model.checkNow()
        }
        median("open the history") { model.browserOpened() }
        median("delete one copy") { model.delete(model.items[5]) }
        median("mark one as pinned") { model.togglePin(model.items[9]) }
        for _ in 0..<rounds { model.browserClosed() }

        let (quick, host, window) = await fullSearch(copies: model) { quick, host in median("open Search") { quick.opened(); host.layoutSubtreeIfNeeded() } }

        var keys: [Work] = [], answers: [Work] = [], waits: [Double] = [], slowest = (name: "", time: Work())
        for _ in 0..<rounds {
            for text in ["report", "budget no", "vendor 41", "18% of 240"] {
                for end in text.indices {
                    let typed = String(text[...end])
                    let work = time { quick.query = typed; host.layoutSubtreeIfNeeded() }
                    keys.append(work)
                    if work > slowest.time { slowest = (typed, work) }
                    let clock = CACurrentMediaTime()
                    let result = await frames.measure(for: 0, self) {
                        _ = await until(1) { quick.items.contains { $0.file != nil } || QuickMatcher.fileWords(typed) == nil }
                    }
                    if end == text.index(after: text.startIndex), quick.items.contains(where: { $0.file != nil }) { waits.append((CACurrentMediaTime() - clock) * 1000) }
                    answers.append(result.longest)
                }
                quick.query = ""
                host.layoutSubtreeIfNeeded()
                await wait(0.15)
            }
        }
        report("a key in Search, middle", middle(keys))
        report("a key in Search, slowest “\(slowest.name)”", slowest.time)
        report("files arrive, middle", middle(answers))
        report("files arrive, longest pass", answers.max() ?? Work())
        report("from key to files, clock", middle(waits), "ms")

        let finder = model.finder
        var ranked: [Double] = [], shown: [Work] = []
        for _ in 0..<rounds {
            for text in ["r", "re", "rep", "report", "copy number 199", "zzzz"] {
                let clock = CACurrentMediaTime()
                let start = Work.now
                finder.query = text
                await finder.settled()
                shown.append(.now - start)
                ranked.append((CACurrentMediaTime() - clock) * 1000)
            }
            finder.query = ""
        }
        report("a key in Clipboard, main thread", middle(shown))
        report("a key in Clipboard, main thread, longest", shown.max() ?? Work())
        report("a key in Clipboard, clock", middle(ranked), "ms")
        median("arrow down in Clipboard") { finder.move(by: 1) }
        model.stop()
        withExtendedLifetime(window) {}
        controller.start()
        await scrolling(copies)
    }

    /// Search with 500 apps and 200,000 files. The scan that opening starts brings the real apps, so they are set once more after it.
    private func fullSearch(copies: ClipboardModel? = nil, opening: (QuickModel, NSView) -> Void = { _, _ in }) async -> (QuickModel, NSView, NSWindow) {
        let quick = QuickModel(preferences: services.preferences, folder: folder.appending(path: "home/search"), finder: ManyFiles())
        let apps = (0..<500).map { AppEntry(name: "\(ManyFiles.words[$0 % 16].capitalized) Vendor \($0) Pro", path: "/Applications/\($0).app", version: "1.0") }
        quick.setApps(apps)
        quick.perform = { _ in }
        quick.act = { _ in }
        quick.clipboard = copies
        let host = NSHostingView(rootView: QuickView(model: quick, paster: Paster(preferences: services.preferences, dismiss: {})).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 612, height: 372), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        await wait(1)
        opening(quick, host)
        await wait(1)
        quick.setApps(apps)
        return (quick, host, window)
    }

    // MARK: Budgets

    /// The four of the five budgets that need a running notch, for `scripts/speed.sh`. Launch is the fifth.
    func budgets(rounds: Int = 3) async {
        print(String(format: "rate | %.2f", Self.instructionsPerMillisecond()))
        _ = await ManyFiles().files(named: ["zz"], opened: false)
        fill()
        pretendKeyboard()
        controller.start()
        // By then the first page was drawn once where nobody sees it.
        await wait(3)
        let frames = Frames()
        func opening(_ name: String, _ act: () -> Void) async {
            var longest: [Work] = []
            // The first round also loads fonts and symbols, once for each launch.
            for round in 0...rounds {
                pointer = CGPoint(x: Self.laptop.axis, y: 900)
                let opened = await frames.measure(for: 0.6, self, act)
                if round > 0 { longest.append(opened.longest) } else { report("the first time, \(name)", opened.longest) }
                controller.close()
                // Until it has faded, the old panel is taken again, which costs nothing.
                await wait(1)
            }
            budget(name, middle(longest))
        }
        await opening("open") { controller.openShown(on: laptop, at: CGPoint(x: Self.laptop.axis, y: 940)) }
        await opening("search") { controller.toggle(.quick) }

        let (quick, host, window) = await fullSearch()
        var keys: [Work] = []
        // Without a pause between the letters. In one, macOS draws the files that arrive at a moment of its own, and by chance that was counted or not.
        for _ in 0..<rounds {
            let start = Work.now
            for end in 1..."report".count {
                quick.query = String("report".prefix(end))
                host.layoutSubtreeIfNeeded()
            }
            keys.append(.now - start)
            quick.query = ""
            host.layoutSubtreeIfNeeded()
            await wait(0.1)
        }
        budget("keys", middle(keys))
        withExtendedLifetime(window) {}

        let steps = await scroll(manyCopies(20_000), steps: 120)
        budget("scroll", steps.reduce(Work(), +))
    }

    /// Printed as "budget | name | millions of instructions". Without a counter, as on a virtual Mac, the time is compared with work whose size is known.
    private func budget(_ name: String, _ work: Work) {
        let counts = work.instructions > 0 && arguments.count < 4
        print(String(format: "budget | %@ | %.1f | %@", name, counts ? work.instructions : work.ms * Self.instructionsPerMillisecond(), counts ? "counted" : "timed"))
    }

    /// The best of a few, in millions.
    private static func instructionsPerMillisecond() -> Double {
        reference / (0..<9).map { _ in referenceWork().ms }.min()!
    }
    private static func referenceWork() -> Work {
        let start = Work.now
        var words: [String: Int] = [:]
        for number in 0..<4000 { words["word \(number % 700)", default: 0] += number }
        return withExtendedLifetime(words) { .now - start }
    }
    /// What drawing gets done in the time this takes, in millions. Fewer than the 20 it is made of, because drawing waits for memory more often.
    private static let reference = 7.5

    /// Letters that arrive before Search has drawn once. All of them have to end up in the field. Then what closing draws.
    func earlyLetters() async {
        // All but Search, which keeps its text while it shows sample data.
        ActivityID.allCases.filter { $0 != .countdown }.forEach { services.model(for: $0).loadDemo() }
        pretendKeyboard()
        controller.start()
        await wait(0.5)
        func type(_ word: String) {
            for letter in word {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    laptop.panel.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: laptop.panel.windowNumber,
                                                            context: nil, characters: String(letter), charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0)!)
                }
            }
        }
        for (name, tall) in [("Search", NotchState.Tall.quick), ("Clipboard", .clipboard)] {
            func text() -> String { tall == .quick ? services.quick.query : services.clipboard.finder.query }
            controller.toggle(tall)
            type("early")
            await wait(0.6)
            expect("letters typed before \(name) was drawn arrive", text() == "early", "“\(text())”")
            // Again before the old one has faded, when it is still in the window.
            for pause in [0.0, 0.05, 0.2] {
                controller.close()
                if pause > 0 { await wait(pause) }
                controller.toggle(tall)
                type("again")
                await wait(0.6)
                expect("\(name) opened again after \(pause) s starts empty and takes letters", text() == "again", "“\(text())”")
            }
            controller.close()
            await wait(0.6)
            controller.toggle(tall)
            await wait(0.6)
            // macOS 27 also draws a layer often that costs nothing.
            let drawn = await Redraws.during { controller.close(); await wait(0.6) }.first { $0.times > 10 && $0.ms > 5 }
            expect("nothing in \(name) is drawn again on every frame while it closes", drawn == nil, drawn.map { "\($0.view) \($0.times) times, \(Int($0.ms)) ms" } ?? "")
        }
    }

    /// One wheel step after the other, each drawn before the next. What a frame costs while a list moves.
    func scrolling(_ copies: [ClipboardItem]) async {
        let steps = await scroll(copies, steps: 300)
        report("scroll the history, middle frame", middle(steps))
        report("scroll the history, longest frame", steps.max() ?? Work())
        report("scroll the history, over 8.3 ms", Double(steps.filter { $0.ms > 8.3 }.count), "of 300")
        report("scroll the history, over 16.7 ms", Double(steps.filter { $0.ms > 16.7 }.count), "of 300")
    }

    private func scroll(_ copies: [ClipboardItem], steps count: Int) async -> [Work] {
        services.clipboard.finder.update(copies)
        controller.toggle(.clipboard)
        await wait(1)
        func lists(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(lists) }
        guard let list = lists(laptop.panel.contentView!).max(by: { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }) else {
            expect("the history scrolls", false)
            return [Work()]
        }
        var steps: [Work] = []
        for step in 1...count {
            let start = Work.now
            list.contentView.scroll(to: CGPoint(x: 0, y: Double(step) * 24))
            list.reflectScrolledClipView(list.contentView)
            laptop.panel.contentView!.layoutSubtreeIfNeeded()
            CATransaction.flush()
            await Task.yield()
            steps.append(.now - start)
            if step % 20 == 0 { await wait(0.01) }
        }
        controller.close()
        await wait(0.6)
        return steps
    }
}
