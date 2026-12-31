import AppKit
import Testing
@testable import JPYKit

private let laptop = SceneDisplay(id: "laptop", name: "Built-in", isBuiltIn: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), usable: CGRect(x: 0, y: 38, width: 1512, height: 874))
private let desk = SceneDisplay(id: "desk", name: "Studio Display", isBuiltIn: false, frame: CGRect(x: 1512, y: -300, width: 2560, height: 1440), usable: CGRect(x: 1512, y: -275, width: 2560, height: 1415))
private let office = SceneDisplay(id: "office", name: "Office", isBuiltIn: false, frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080), usable: CGRect(x: -1920, y: 25, width: 1920, height: 1055))

private func scene(_ windows: [(String, CGRect)], on displays: [SceneDisplay] = [laptop, desk], titles: [String?] = []) -> WindowScene {
    let id = UUID()
    return WindowScene(id: id, name: "Work", displays: displays, windows: windows.enumerated().map { index, window in
        .init(app: window.0, mark: WindowScene.mark(titles.indices.contains(index) ? titles[index] : nil, in: id), frame: window.1)
    })
}

/// A made-up window. It can keep its own size, or refuse to move at all.
private final class PaperWindow: OpenWindow, @unchecked Sendable {
    let app: String
    var title: String?
    var frame: CGRect?
    var ownSize: CGSize?
    var isStuck = false
    var moves = 0

    init(_ app: String, _ title: String? = nil, _ frame: CGRect) { (self.app, self.title, self.frame) = (app, title, frame) }

    func place(_ target: CGRect, inside area: CGRect?) {
        moves += 1
        guard !isStuck, frame != nil else { return }
        let size = ownSize ?? target.size
        frame = CGRect(origin: area.map { WindowGeometry.origin(for: size, wanted: target, in: $0) } ?? target.origin, size: size)
    }
}

private final class PaperDesk: @unchecked Sendable {
    var windows: [PaperWindow] = []
    var reads = 0
    var keeper: SceneKeeper { SceneKeeper { [self] in reads += 1; return windows } }
}

@Suite struct WindowSceneTests {
    private let left = CGRect(x: 0, y: 38, width: 756, height: 874), right = CGRect(x: 756, y: 38, width: 756, height: 874)

    @Test func theSameDisplaysBringBackTheVeryPlace() {
        // Half over the edge and behind the Dock, as somebody left it.
        let frames = [CGRect(x: -300, y: 500, width: 800, height: 482), CGRect(x: 1400, y: 60, width: 500, height: 400)]
        #expect(scene(frames.map { ("a", $0) }).places(on: [laptop, desk]) == frames)
    }

    @Test func aDisplayThatStandsElsewhereTakesItsWindowsAlong() {
        var moved = desk
        (moved.frame.origin, moved.usable.origin) = (CGPoint(x: -2560, y: 0), CGPoint(x: -2560, y: 25))
        #expect(scene([("a", CGRect(x: 1612, y: -200, width: 900, height: 700)), ("b", left)]).places(on: [laptop, moved]) == [CGRect(x: -2460, y: 100, width: 900, height: 700), left])
    }

    @Test func anotherDisplayTakesOverAndAMissingOneSendsThemHome() {
        let halves = scene([("a", CGRect(x: 1512, y: -275, width: 1280, height: 1415)), ("b", right)])
        #expect(halves.places(on: [laptop, office]) == [CGRect(x: -1920, y: 25, width: 960, height: 1055), right], "Half of one display is half of the other.")
        #expect(halves.places(on: [laptop]) == [left, right])
        #expect(halves.places(on: [office]).allSatisfy { office.usable.contains($0) }, "With the lid closed")
    }

    @Test func nothingEndsUpOutOfSight() {
        var random = Seeded(state: 7)
        func number(_ range: ClosedRange<Double>) -> Double { Double.random(in: range, using: &random).rounded() }
        for _ in 0..<2000 {
            let frame = CGRect(x: number(-6000...6000), y: number(-4000...4000), width: number(60...6000), height: number(40...4000))
            for now in [[laptop], [office], [laptop, office], [office, desk]] {
                let place = scene([("a", frame)]).places(on: now)[0]
                #expect(now.contains { $0.usable.insetBy(dx: -1, dy: -1).contains(place) }, "\(frame) went to \(place)")
            }
        }
    }

    @Test func aWindowIsKnownByItsTitle() {
        let saved = scene([("mail", left), ("mail", right), ("notes", left)], titles: ["Inbox", "Drafts", "Ideas"])
        func open(_ app: String, _ title: String, _ frame: CGRect = .init(x: 9, y: 99, width: 400, height: 300)) -> WindowScene.Window { .init(app: app, mark: WindowScene.mark(title, in: saved.id), frame: frame) }
        func matches(_ list: [WindowScene.Window]) -> [Int?] { saved.matches(in: list, at: saved.windows.map(\.frame)) }
        #expect(matches([open("mail", "Drafts"), open("notes", "Ideas"), open("mail", "Inbox")]) == [2, 0, 1])
        #expect(matches([open("mail", "Drafts")]) == [nil, 0, nil], "The one that is there, not the first in the list.")
        #expect(matches([open("notes", "Shopping"), open("chat", "Inbox")]) == [nil, nil, 0], "Another title is still the window of that app. Another app is not.")
        #expect(matches([open("mail", "Inbox (3)"), open("mail", "Outbox")]) == [0, 1, nil], "Titles change, so the order decides.")
    }

    @Test func windowsThatLookAlikeStayWhereTheyAre() {
        let saved = scene([("terminal", left), ("terminal", right)], titles: ["zsh", "zsh"]), mark = WindowScene.mark("zsh", in: saved.id)
        #expect(saved.matches(in: [.init(app: "terminal", mark: mark, frame: right), .init(app: "terminal", mark: mark, frame: left)], at: [left, right]) == [1, 0])
    }

    @Test func aTitleIsNeverKept() throws {
        let id = UUID(), mark = try #require(WindowScene.mark("Letter of resignation", in: id))
        #expect(mark == WindowScene.mark("Letter of resignation", in: id) && mark != WindowScene.mark("Letter of resignatioN", in: id))
        #expect(WindowScene.mark("", in: id) == nil && WindowScene.mark(nil, in: id) == nil)
        // One in 65,536, so thousands of titles share each number and none can be proven.
        let others = (0..<400_000).lazy.filter { WindowScene.mark("Title \($0)", in: id) == mark }
        #expect(others.first != nil)
    }

    @Test func aDamagedSceneIsLeftOut() {
        #expect(scene([("a", left)]).isReasonable && !scene([]).isReasonable && !scene([("a", left)], on: []).isReasonable)
        #expect(!scene([("a", CGRect(x: 1e9, y: 0, width: 10, height: 10))]).isReasonable && !scene([("a", CGRect(x: 0, y: 0, width: 0, height: 10))]).isReasonable)
    }
}

@Suite struct SceneKeeperTests {
    private let desk2 = PaperDesk()
    private let left = CGRect(x: 0, y: 38, width: 756, height: 874), right = CGRect(x: 756, y: 38, width: 756, height: 874), loose = CGRect(x: 200, y: 200, width: 500, height: 400)

    @Test func placesWhatIsThereAndTakesItBack() async throws {
        let mail = PaperWindow("mail", "Inbox", left), notes = PaperWindow("notes", "Ideas", right), music = PaperWindow("music", nil, loose)
        desk2.windows = [mail, notes]
        let keeper = desk2.keeper
        let saved = try #require(await keeper.scene(UUID(), named: "Work", on: [laptop, desk]))
        #expect(saved.windows.map(\.frame) == [left, right] && saved.displays == [laptop, desk] && saved.appCount == 2)

        // Notes is closed, Mail and its new window were moved, and Music was never part of it.
        let extra = PaperWindow("mail", "New message", right)
        mail.frame = loose
        desk2.windows = [extra, music, mail]
        #expect(await keeper.bringBack(saved, on: [laptop, desk], gap: 0) == .init(placed: 1, total: 2))
        #expect(mail.frame == left && extra.moves == 0 && music.moves == 0)

        #expect(await keeper.undo(on: [laptop, desk], gap: 0) == .init(placed: 1, total: 1))
        #expect(mail.frame == loose)
        #expect(await keeper.undo(on: [laptop, desk], gap: 0).placed == 0, "One step")
        #expect(mail.frame == loose)
    }

    @Test func countsOnlyWhatReallyStandsThere() async throws {
        let stuck = PaperWindow("a", nil, left), gone = PaperWindow("b", nil, left), there = PaperWindow("c", nil, right), small = PaperWindow("d", nil, left)
        desk2.windows = [stuck, gone, there, small]
        let keeper = desk2.keeper, saved = try #require(await keeper.scene(UUID(), named: "Work", on: [laptop]))
        (stuck.frame, stuck.isStuck, gone.frame, small.frame, small.ownSize) = (loose, true, nil, loose, CGSize(width: 300, height: 300))
        #expect(await keeper.bringBack(saved, on: [laptop], gap: 0) == .init(placed: 2, total: 4))
        #expect(there.moves == 0 && small.frame?.origin == left.origin)
    }

    @Test func undoAfterADisplayLeftStaysInSight() async throws {
        let mail = PaperWindow("mail", nil, left), far = CGRect(x: 3000, y: 200, width: 900, height: 700)
        desk2.windows = [mail]
        let keeper = desk2.keeper, saved = try #require(await keeper.scene(UUID(), named: "Work", on: [laptop, desk]))
        mail.frame = far
        #expect(await keeper.bringBack(saved, on: [laptop, desk], gap: 0).placed == 1)
        #expect(await keeper.undo(on: [laptop], gap: 0).placed == 1)
        let frame = try #require(mail.frame)
        #expect(laptop.usable.contains(frame))
    }

    @Test func nothingOpenIsNoScene() async {
        #expect(await desk2.keeper.scene(UUID(), named: "Work", on: [laptop]) == nil)
        desk2.windows = [PaperWindow("a", nil, left)]
        #expect(await desk2.keeper.scene(UUID(), named: "Work", on: []) == nil)
    }
}

private struct OpenDoor: WindowControl {
    var isOpen: @Sendable () -> Bool = { true }
    func hasAccess(to app: WindowsModel.Target?) -> Bool { isOpen() }
    func requestAccess(to app: WindowsModel.Target?) {}
    func front(of pid: pid_t, area: SnapArea) async throws -> FrontWindow { throw WindowFailure.noWindow }
    func perform(_ action: WindowAction, pid: pid_t, area: SnapArea, cycles: Bool) async throws -> FrontWindow { throw WindowFailure.noWindow }
}

@MainActor @Suite struct ScenesTests {
    private let paper = PaperDesk()
    private let defaults = MemoryDefaults()
    private let news = NotificationCenter()
    private let left = CGRect(x: 0, y: 38, width: 756, height: 874), loose = CGRect(x: 200, y: 200, width: 500, height: 400)

    /// What the Mac says, changed by a test.
    private final class Mac {
        var displays = [laptop]
        var sinceInput = 60.0
        var asked = 0
        var mayMove = true
        var isLocked = false
    }
    private let mac = Mac()

    private func makeModel(returning: Duration = .seconds(3600), patience: Duration = .seconds(3600)) -> ScenesModel {
        let mac = mac
        return ScenesModel(defaults: defaults, world: .init(keeper: paper.keeper, displays: { mac.displays }, sinceInput: { mac.asked += 1; return mac.sinceInput }, isLocked: { mac.isLocked }, news: (news, news),
                                                           waits: .init(settling: .milliseconds(5), returning: returning, quiet: 0.01, patience: patience)), mayMove: { mac.mayMove })
    }

    private func save(_ model: ScenesModel, _ name: String) async {
        model.name = name
        model.save()
        await model.settle()
    }

    private func displaysChange(_ displays: [SceneDisplay]) {
        mac.displays = displays
        news.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // MARK: The list

    @Test func savesUnderANameAndRemembersIt() async throws {
        paper.windows = [PaperWindow("com.example.mail", "Letter to my doctor", left)]
        let model = makeModel()
        await save(model, "  Work\n")
        await save(model, "Work")
        #expect(model.list.map(\.name) == ["Work", "Work 2"] && model.notice?.text == "Saved 1 window" && !model.isNaming)
        #expect(makeModel().list == model.list)
        let stored = try #require(defaults.data(forKey: ScenesModel.key).map { String(decoding: $0, as: UTF8.self) })
        #expect(stored.contains("com.example.mail") && !stored.contains("doctor"))
        #expect(!String(describing: model.list).contains("doctor"))
        model.name = " \u{200B}"
        #expect(!model.canSave)
    }

    @Test func withoutAccessNothingHappens() async {
        paper.windows = [PaperWindow("a", nil, left)]
        let model = makeModel()
        await save(model, "Work")
        (mac.mayMove, paper.reads) = (false, 0)
        #expect(!model.bringBack(model.list[0].id) && !model.isAllowed)
        await save(model, "Travel")
        #expect(paper.reads == 0 && model.list.count == 1)
    }

    @Test func damagedDataLosesOnlyThat() {
        let good = scene([("a", left)]), bad = scene([("a", CGRect(x: 1e12, y: 0, width: 5, height: 5))])
        defaults.set(try? JSONEncoder().encode([bad, good]), forKey: ScenesModel.key)
        #expect(makeModel().list == [good])
        defaults.set(Data("nonsense".utf8), forKey: ScenesModel.key)
        #expect(makeModel().list.isEmpty)
    }

    @Test func keepsNoMoreThanTheLimit() async {
        paper.windows = [PaperWindow("a", nil, left)]
        let model = makeModel()
        for number in 0..<WindowScene.limit + 2 { await save(model, "\(number)") }
        #expect(model.list.count == WindowScene.limit && model.isFull)
    }

    // MARK: One step back

    @Test func undoTakesBackTheLastThing() async throws {
        let mail = PaperWindow("a", nil, left)
        paper.windows = [mail]
        let model = makeModel()
        await save(model, "Work")
        await save(model, "Travel")
        let work = model.list[0]
        var said: [String] = []
        model.say = { said.append([$0, $1.text].compactMap { $0 }.joined(separator: ": ")) }

        mail.frame = loose
        #expect(model.bringBack(work.id))
        await model.settle()
        #expect(mail.frame == left && model.step == .windows && model.commands.contains(.undoScene))
        model.undo()
        await model.settle()
        #expect(mail.frame == loose && model.step == nil && !model.commands.contains(.undoScene))
        #expect(said == ["Work: 1 window placed", "1 window put back"])

        model.delete(work.id)
        #expect(model.list.map(\.name) == ["Travel"])
        model.undo()
        #expect(model.list.map(\.name) == ["Work", "Travel"] && model.step == nil)

        model.bring(work.id, with: desk)
        model.saveAgain(work.id)
        await model.settle()
        #expect(model.list[0].windows[0].frame == loose && model.list[0].comesWith == desk && model.list[0].name == "Work")
        model.undo()
        #expect(model.list[0].windows[0].frame == left && model.list[0].comesWith == desk)
    }

    @Test func nothingPlacedHasNothingToUndo() async {
        paper.windows = [PaperWindow("a", nil, left)]
        let model = makeModel()
        await save(model, "Work")
        paper.windows = []
        model.bringBack(model.list[0].id)
        await model.settle()
        #expect(model.notice == .init(text: "No window placed", isProblem: true) && model.step == nil)
        model.saveAgain(model.list[0].id)
        await model.settle()
        #expect(model.notice?.isProblem == true && model.list[0].windows.count == 1, "Nothing open does not empty a scene.")
    }

    @Test func escapeLeavesTheFormThenTheScenes() {
        let model = makeModel()
        model.startNaming()
        #expect(model.escape() && model.isShown && !model.isNaming)
        #expect(model.escape() && !model.isShown && !model.escape())
    }

    // MARK: By itself

    /// Mail stands loose, and its scene waits for the desk.
    private func waiting(returning: Duration = .seconds(3600), patience: Duration = .seconds(3600)) async -> (ScenesModel, PaperWindow) {
        let mail = PaperWindow("a", nil, left)
        paper.windows = [mail]
        let model = makeModel(returning: returning, patience: patience)
        await save(model, "Work")
        model.bring(model.list[0].id, with: desk)
        mail.frame = loose
        model.start()
        return (model, mail)
    }

    @Test func comesBackOnceWhenItsDisplayConnects() async throws {
        let (model, mail) = await waiting()
        displaysChange([laptop, office])
        displaysChange([laptop, desk])
        try await eventually("it is brought back") { model.step == .windows }
        #expect(mail.frame == left && model.isShown)
        mail.frame = loose
        // The Dock moves, or a resolution changes.
        let moves = mail.moves
        mac.asked = 0
        for _ in 0..<3 { displaysChange([desk, laptop]) }
        try await Task.sleep(for: .milliseconds(60))
        #expect(mail.moves == moves && mac.asked == 0)
        model.stop()
    }

    @Test func whatIsConnectedAlreadyMovesNothing() async throws {
        mac.displays = [laptop, desk]
        let (model, mail) = await waiting()
        displaysChange([laptop, desk])
        // Asleep there is no display at all, and one that wakes slowly was never away.
        displaysChange([])
        displaysChange([laptop])
        try await Task.sleep(for: .milliseconds(60))
        displaysChange([laptop, desk])
        try await Task.sleep(for: .milliseconds(60))
        #expect(mail.moves == 0 && mac.asked == 0)
        model.stop()
    }

    @Test func oneThatWasReallyAwayIsNewAgain() async throws {
        mac.displays = [laptop, desk]
        let (model, mail) = await waiting(returning: .milliseconds(5))
        // On a slow Mac the wait may not be over yet, so it leaves again.
        for _ in 0..<200 where mail.moves == 0 {
            for displays in [[laptop], [laptop, desk]] {
                displaysChange(displays)
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        try await eventually("it is brought back") { mail.frame == left && model.step == .windows }
        model.stop()
    }

    @Test func waitsForWhoeverTypesOrDrags() async throws {
        let (model, mail) = await waiting()
        mac.sinceInput = 0
        displaysChange([laptop, desk])
        try await eventually("it looks a few times") { mac.asked > 3 }
        #expect(mail.moves == 0)
        mac.sinceInput = 5
        try await eventually("it is brought back") { model.step == .windows }
        #expect(mail.frame == left)
        model.stop()
    }

    /// Plugged in at the login window.
    @Test func waitsUntilTheMacIsUnlocked() async throws {
        let (model, mail) = await waiting()
        mac.isLocked = true
        displaysChange([laptop, desk])
        try await Task.sleep(for: .milliseconds(60))
        #expect(mail.moves == 0 && mac.asked == 0)
        mac.isLocked = false
        news.post(name: DisplayArrivals.unlocked, object: nil)
        try await eventually("it is brought back") { model.step == .windows }
        #expect(mail.frame == left)
        model.stop()
    }

    @Test func givesUpInsteadOfMovingMuchLater() async throws {
        let (model, mail) = await waiting(patience: .milliseconds(30))
        mac.sinceInput = 0
        displaysChange([laptop, desk])
        var asked = -1
        try await eventually("it stops asking") {
            defer { asked = mac.asked }
            return asked > 0 && asked == mac.asked && !model.isWorking
        }
        mac.sinceInput = 60
        try await Task.sleep(for: .milliseconds(60))
        #expect(mail.moves == 0)
        model.stop()
    }

    @Test func watchesOnlyWhileASceneWaitsForADisplay() async throws {
        let (model, mail) = await waiting()
        model.bring(model.list[0].id, with: nil)
        displaysChange([laptop, desk])
        try await Task.sleep(for: .milliseconds(40))
        model.bring(model.list[0].id, with: office)
        model.stop()
        displaysChange([laptop, office])
        try await Task.sleep(for: .milliseconds(40))
        #expect(mail.moves == 0 && mac.asked == 0)
    }

    @Test func saysWhenItMayNotMoveThem() async throws {
        let (model, mail) = await waiting()
        var said: [String] = []
        model.say = { said.append("\($0 ?? ""): \($1.text)") }
        mac.mayMove = false
        displaysChange([laptop, desk])
        try await eventually("it says so") { said == ["Work: Not allowed"] }
        #expect(mail.moves == 0)
        model.stop()
    }

    @Test func aDisplayBringsOneSceneOnly() async {
        paper.windows = [PaperWindow("a", nil, left)]
        mac.displays = [laptop, desk]
        let model = makeModel()
        await save(model, "Work")
        await save(model, "Travel")
        #expect(model.displays(for: model.list[0]) == [desk])
        model.bring(model.list[0].id, with: desk)
        model.bring(model.list[1].id, with: desk)
        #expect(model.list.map(\.comesWith) == [nil, desk])
        mac.displays = [laptop]
        #expect(model.displays(for: model.list[1]) == [desk], "Still there to choose while it is away.")
    }

    // MARK: Around it

    @Test func windowsStartsAndStopsTheWatch() async throws {
        let (first, mail) = await waiting()
        first.stop()
        let mac = mac
        mac.displays = [laptop]
        let model = WindowsModel(control: OpenDoor(), frontApp: { nil }, defaults: defaults,
                                 scenes: .init(keeper: paper.keeper, displays: { mac.displays }, sinceInput: { 60 }, isLocked: { false }, news: (news, news), waits: .init(settling: .milliseconds(5), quiet: 0)), news: (NotificationCenter(), NotificationCenter()))
        #expect(model.scenes.list.count == 1)
        displaysChange([laptop, desk])
        try await Task.sleep(for: .milliseconds(40))
        #expect(mail.moves == 0, "Not in use")
        mac.displays = [laptop]
        model.start()
        displaysChange([laptop, desk])
        try await eventually("it is brought back") { mail.moves > 0 && model.scenes.step == .windows }
        model.scenes.startNaming()
        #expect(model.escape() && model.escape() && !model.escape())
        model.stop()
    }

    @Test func searchFindsThem() {
        let services = Screen.demoServices(), model = services.windows.scenes
        services.quick.perform = { _ in }
        func titles(_ query: String) -> [String] {
            services.quick.query = query
            return services.quick.items.map(\.title)
        }
        #expect(titles("bring back work").first == "Bring back Work")
        #expect(titles("scene travel").first == "Bring back Travel")
        #expect(titles("save windows").first == "Save windows as a scene")
        #expect(!titles("undo scene").contains("Undo the last scene"), "Nothing to undo")
        model.showDemo(nil, step: .windows)
        #expect(titles("undo scene ").first == "Undo the last scene")
        #expect(QuickItem(content: .command(.scene(model.list[0].id, name: "Work"))).shortcutAction != nil, "A scene can have a shortcut.")
    }

    @Test func aRealDisplayIsKnownByTheSameNameEachTime() {
        let first = SceneDisplay.connected(), again = SceneDisplay.connected()
        #expect(first == again && first.count == NSScreen.screens.count && first.allSatisfy { !$0.id.isEmpty && !$0.name.isEmpty && $0.frame.contains($0.usable) })
        #expect(DisplayArrivals.sinceKeyOrDrag() >= 0)
    }
}
