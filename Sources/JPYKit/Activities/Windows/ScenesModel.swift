import Foundation
import Observation

/// Saves where windows stand and puts them back.
@MainActor @Observable
final class ScenesModel {
    /// What Undo takes back.
    enum Step: Equatable {
        case windows
        case deleted(WindowScene, at: Int)
        case replaced(WindowScene)
    }

    struct Notice: Equatable {
        var text: String
        var isProblem = false
    }

    /// The Mac around it. Replaced in tests.
    struct World {
        var keeper = SceneKeeper()
        var displays: @MainActor () -> [SceneDisplay] = SceneDisplay.connected
        var sinceInput: () -> TimeInterval = DisplayArrivals.sinceKeyOrDrag
        var isLocked: () -> Bool = DisplayArrivals.isMacLocked
        var news: (displays: NotificationCenter, lock: NotificationCenter) = (.default, DistributedNotificationCenter.default())
        var waits = DisplayArrivals.Waits()
    }

    private(set) var list: [WindowScene] { didSet { if list != oldValue { store() } } }
    /// Whether jpy may move any window at all.
    var isAllowed = false
    /// On the tile, in place of the layouts.
    var isShown = false
    var isNaming = false
    var name = ""
    private(set) var isWorking = false
    private(set) var notice: Notice?
    private(set) var step: Step?

    /// For when no tile shows it. The name is short.
    @ObservationIgnored var say: (_ name: String?, Notice) -> Void = { _, _ in }

    @ObservationIgnored private let mayMove: () -> Bool
    @ObservationIgnored private let gap: () -> CGFloat
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private let world: World
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var arrivals: DisplayArrivals?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isDemo = false

    /// Not among the preferences, so scenes stay out of setups and backups.
    static let key = "windowScenes"

    /// Without defaults everything stays in memory.
    init(defaults: UserDefaults?, world: World = World(), gap: @escaping () -> CGFloat = { 0 }, mayMove: @escaping () -> Bool) {
        (self.defaults, self.world, self.gap, self.mayMove) = (defaults, world, gap, mayMove)
        let saved = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([WindowScene].self, from: $0) } ?? []
        list = Array(saved.filter(\.isReasonable).prefix(WindowScene.limit))
    }

    var isFull: Bool { list.count >= WindowScene.limit }
    var canSave: Bool { !isFull && !isWorking && UntrustedText.line(name, limit: WindowScene.nameLimit) != nil }

    /// Watches displays only while a scene waits for one.
    func start() {
        isRunning = true
        followDisplays()
    }

    func stop() {
        isRunning = false
        followDisplays()
    }

    func startNaming() { (isShown, isNaming, name) = (true, true, "") }

    /// Opened again later, the tile starts with the layouts.
    func leave() { (isShown, isNaming, notice) = (false, false, nil) }

    func escape() -> Bool {
        if isNaming { isNaming = false } else if isShown { isShown = false } else { return false }
        return true
    }

    /// Waits for the windows in progress.
    func settle() async { await work?.value }

    // MARK: Windows

    func save() {
        guard canSave else { return }
        let name = freeName(name)
        work { [self] in
            guard let scene = await world.keeper.scene(UUID(), named: name, on: world.displays()) else { return notice = Self.nothingOpen }
            list.append(scene)
            (isNaming, self.name) = (false, "")
            notice = Notice(text: "Saved \(WindowScene.count(scene.windows.count))")
        }
    }

    /// Keeps its name and its display.
    func saveAgain(_ id: WindowScene.ID) {
        work { [self] in
            guard let old = self[id], let new = await world.keeper.scene(id, named: old.name, on: world.displays()) else { return notice = Self.nothingOpen }
            guard let index = list.firstIndex(where: { $0.id == id }) else { return }
            var scene = list[index]
            (scene.windows, scene.displays) = (new.windows, new.displays)
            (list[index], step) = (scene, .replaced(old))
            notice = Notice(text: "Saved \(WindowScene.count(scene.windows.count))")
        }
    }

    /// False without access, so the caller can show the tile instead.
    @discardableResult
    func bringBack(_ id: WindowScene.ID) -> Bool {
        guard let scene = self[id] else { return true }
        return work { [self] in
            let answer = await world.keeper.bringBack(scene, on: world.displays(), gap: gap())
            if answer.placed > 0 { step = .windows }
            tell(scene.name, answer.notice)
        }
    }

    @discardableResult
    func undo() -> Bool {
        switch step {
        case nil: break
        case .deleted(let scene, let index):
            if !isFull { list.insert(scene, at: min(index, list.count)) }
            (step, notice) = (nil, nil)
        case .replaced(let scene):
            if let index = list.firstIndex(where: { $0.id == scene.id }) { (list[index].windows, list[index].displays) = (scene.windows, scene.displays) }
            (step, notice) = (nil, nil)
        case .windows:
            return work { [self] in
                step = nil
                let answer = await world.keeper.undo(on: world.displays(), gap: gap())
                tell(nil, Notice(text: "\(WindowScene.count(answer.placed)) put back"))
            }
        }
        return true
    }

    private static let nothingOpen = Notice(text: "No window to save", isProblem: true)

    private func tell(_ name: String?, _ notice: Notice) {
        self.notice = notice
        say(name.map { NextEvent.short($0) }, notice)
    }

    /// One after the other, because each reads where the last one left the windows.
    @discardableResult
    private func work(_ body: @escaping () async -> Void) -> Bool {
        guard !isDemo else { return true }
        isAllowed = mayMove()
        guard isAllowed else { return false }
        let previous = work
        isWorking = true
        let next = Task {
            await previous?.value
            await body()
        }
        work = next
        Task {
            await next.value
            if work == next { isWorking = false }
        }
        return true
    }

    func checkAccess() { if !isDemo { isAllowed = mayMove() } }

    // MARK: The list

    subscript(id: WindowScene.ID) -> WindowScene? { list.first { $0.id == id } }

    func rename(_ id: WindowScene.ID, to name: String) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        list[index].name = freeName(name, except: id)
    }

    func delete(_ id: WindowScene.ID) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let scene = list.remove(at: index)
        (step, notice) = (.deleted(scene, at: index), Notice(text: "\(NextEvent.short(scene.name)) is deleted"))
    }

    /// One scene for each display, the last one chosen.
    func bring(_ id: WindowScene.ID, with display: SceneDisplay?) {
        list = list.map { scene in
            var scene = scene
            if scene.id == id { scene.comesWith = display } else if let display, scene.comesWith?.id == display.id { scene.comesWith = nil }
            return scene
        }
    }

    /// Those that can be connected: the ones it was saved with, and the ones that are there now.
    func displays(for scene: WindowScene) -> [SceneDisplay] {
        let all = [scene.comesWith].compactMap { $0 } + scene.displays + (isDemo ? [] : world.displays())
        return all.filter { !$0.isBuiltIn }.reduce(into: []) { result, display in
            if !result.contains(where: { $0.id == display.id }) { result.append(display) }
        }
    }

    private func freeName(_ name: String, except id: WindowScene.ID? = nil) -> String {
        let name = WindowScene.cleaned(name), taken = Set(list.filter { $0.id != id }.map(\.name))
        guard taken.contains(name) else { return name }
        return (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains($0) }!
    }

    private func store() {
        followDisplays()
        guard !isDemo, let defaults, let data = try? JSONEncoder().encode(list) else { return }
        defaults.set(data, forKey: Self.key)
    }

    // MARK: By itself

    private func followDisplays() {
        guard isRunning, !isDemo, list.contains(where: { $0.comesWith != nil }) else {
            arrivals?.stop()
            return arrivals = nil
        }
        guard arrivals == nil else { return }
        let arrivals = DisplayArrivals(displays: { [world] in Set(world.displays().map(\.id)) }, sinceInput: world.sinceInput, isLocked: world.isLocked, news: world.news, waits: world.waits) { [weak self] in
            self?.connected($0)
        }
        arrivals.start()
        self.arrivals = arrivals
    }

    private func connected(_ displays: Set<String>) {
        guard let scene = list.first(where: { $0.comesWith.map { displays.contains($0.id) } == true }) else { return }
        // Whoever opens the tile now looks for Undo.
        if bringBack(scene.id) { isShown = true } else { tell(scene.name, Notice(text: "Not allowed", isProblem: true)) }
    }

    // MARK: Demo

    func loadDemo() {
        isDemo = true
        isAllowed = true
        list = WindowScene.demo
    }

    func showDemo(_ notice: Notice?, step: Step? = nil, list: [WindowScene]? = nil, isAllowed: Bool = true) {
        isShown = true
        (self.notice, self.step, self.isAllowed) = (notice, step, isAllowed)
        if let list { self.list = list }
    }
}

extension QuickCommand {
    var isAboutScenes: Bool {
        switch self {
        case .saveScene, .scene, .undoScene: true
        default: false
        }
    }
}

extension ScenesModel {
    /// For Search.
    var commands: [QuickCommand] { list.map { .scene($0.id, name: $0.name) } + (step == .windows ? [.undoScene] : []) }
}

extension ScenesModel.Notice {
    /// Beside the camera, with the name of the scene on the other side.
    func event(_ name: String?) -> HUDEvent {
        HUDEvent(kind: .paste, symbol: ActivityID.windows.symbol, tint: isProblem ? Theme.orange : Theme.primary, text: text, leading: name)
    }
}

extension SceneKeeper.Answer {
    var notice: ScenesModel.Notice {
        switch placed {
        case 0: ScenesModel.Notice(text: "No window placed", isProblem: true)
        case total: ScenesModel.Notice(text: "\(WindowScene.count(total)) placed")
        default: ScenesModel.Notice(text: "\(placed) of \(total) windows placed")
        }
    }
}

extension WindowScene {
    /// Fixed samples.
    static let demo: [WindowScene] = {
        let laptop = SceneDisplay(id: "demo-laptop", name: "Built-in Display", isBuiltIn: true, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), usable: CGRect(x: 0, y: 38, width: 1512, height: 874))
        let desk = SceneDisplay(id: "demo-desk", name: "Studio Display", isBuiltIn: false, frame: CGRect(x: 1512, y: -300, width: 2560, height: 1440), usable: CGRect(x: 1512, y: -275, width: 2560, height: 1415))
        func scene(_ name: String, _ displays: [SceneDisplay], _ windows: [(app: String, frame: CGRect)]) -> WindowScene {
            WindowScene(name: name, displays: displays, windows: windows.map { Window(app: $0.app, frame: $0.frame) })
        }
        var work = scene("Work", [laptop, desk], [
            ("mail", CGRect(x: 0, y: 38, width: 756, height: 874)), ("chat", CGRect(x: 756, y: 38, width: 756, height: 874)),
            ("editor", CGRect(x: 1512, y: -275, width: 1536, height: 1415)), ("browser", CGRect(x: 3048, y: -275, width: 1024, height: 708)),
            ("terminal", CGRect(x: 3048, y: 433, width: 1024, height: 707)),
        ])
        work.comesWith = desk
        return [work, scene("Recording", [laptop], [("slides", CGRect(x: 0, y: 38, width: 1008, height: 874)), ("notes", CGRect(x: 1008, y: 38, width: 504, height: 874))]),
                scene("Travel", [laptop], [("browser", CGRect(x: 90, y: 90, width: 1060, height: 700)), ("notes", CGRect(x: 980, y: 260, width: 440, height: 560))])]
    }()

    /// The same ones with other names, as many as asked for.
    static func demo(names: [String]) -> [WindowScene] {
        names.enumerated().map { index, name in
            var scene = demo[index % demo.count]
            (scene.id, scene.name) = (UUID(), name)
            return scene
        }
    }
}
