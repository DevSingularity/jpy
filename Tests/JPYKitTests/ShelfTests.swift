import AppKit
import AVFoundation
import Testing
@testable import JPYKit

@MainActor @Suite final class ShelfTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-shelf-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private var store: ShelfStore { ShelfStore(folder: folder.appending(path: "store")) }

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = folder.appending(path: name)
        try Data(name.utf8).write(to: url)
        return url
    }

    private func drop(_ objects: [any NSPasteboardWriting], on model: ShelfModel) -> Bool {
        pasteboard.clearContents()
        pasteboard.writeObjects(objects)
        return model.accept(pasteboard)
    }

    @Test func acceptsSeveralFilesInOrder() throws {
        let model = ShelfModel(store: store)
        let files = [try makeFile("a.txt"), try makeFile("b c.txt")]
        #expect(drop(files.map { $0 as NSURL }, on: model))
        #expect(model.items.map(\.name) == ["a.txt", "b c.txt"])
    }

    @Test func acceptsLinksAndText() {
        let model = ShelfModel(store: store)
        #expect(drop([NSURL(string: "https://example.com/a")!], on: model))
        #expect(drop(["https://example.com/b" as NSString], on: model))
        #expect(drop(["see https://example.com/c" as NSString], on: model))
        #expect(model.items.map(\.content) == [
            .text("see https://example.com/c"),
            .link(ShelfLink(url: URL(string: "https://example.com/b")!)),
            .link(ShelfLink(url: URL(string: "https://example.com/a")!)),
        ])
    }

    @Test func keepsTheTitleABrowserSends() {
        let item = NSPasteboardItem()
        item.setString("https://example.com/", forType: .URL)
        item.setString("Example page", forType: .init("public.url-name"))
        let model = ShelfModel(store: store)
        #expect(drop([item], on: model))
        #expect(model.items.first?.content == .link(ShelfLink(url: URL(string: "https://example.com/")!, title: "Example page")))
    }

    @Test func refusesNothingUseful() {
        let model = ShelfModel(store: store)
        #expect(!drop(["  \n" as NSString], on: model))
        #expect(!drop([folder.appending(path: "never-existed") as NSURL], on: model))
        #expect(model.items.isEmpty)
    }

    @Test func droppingAgainMovesToTheFront() throws {
        let model = ShelfModel(store: store)
        let a = try makeFile("a.txt"), b = try makeFile("b.txt")
        _ = drop([a as NSURL, b as NSURL], on: model)
        let id = model.items[1].id
        #expect(drop([b as NSURL, b as NSURL], on: model))
        #expect(model.items.map(\.name) == ["b.txt", "a.txt"])
        #expect(model.items[0].id == id)
    }

    @Test func survivesRelaunch() throws {
        let model = ShelfModel(store: store)
        _ = drop([try makeFile("a.txt") as NSURL, "note" as NSString, NSURL(string: "https://example.com")!], on: model)
        let relaunched = ShelfModel(store: store)
        relaunched.start()
        #expect(relaunched.items.count == 3)
        #expect(relaunched.items == model.items)
    }

    @Test func unreadableStoreIsSetAside() throws {
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        try Data("nope".utf8).write(to: store.folder.appending(path: "shelf.json"))
        #expect(store.load().isEmpty)
        try Data("nope again".utf8).write(to: store.folder.appending(path: "shelf.json"))
        #expect(store.load().isEmpty)
        let kept = try FileManager.default.contentsOfDirectory(atPath: store.folder.path)
        #expect(kept.count == 2 && kept.allSatisfy { $0.hasPrefix("shelf-unreadable-") })
    }

    @Test func followsAMovedFileAfterRelaunch() async throws {
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL], on: ShelfModel(store: store))
        try FileManager.default.moveItem(at: file, to: folder.appending(path: "renamed.txt"))
        let model = ShelfModel(store: store)
        model.start()
        await model.locateFiles()
        #expect(model.items.first?.name == "renamed.txt")
        #expect(model.missing.isEmpty)
    }

    @Test func marksMissingFilesAndRecovers() async throws {
        let model = ShelfModel(store: store)
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL, "note" as NSString], on: model)
        let id = model.items[0].id
        try FileManager.default.removeItem(at: file)
        await model.locateFiles()
        #expect(model.missing == [id])
        #expect(model.usable.count == 1)

        _ = try makeFile("a.txt")
        await model.locateFiles()
        #expect(model.missing.isEmpty)
    }

    @Test func removingLeavesTheFileAlone() throws {
        let model = ShelfModel(store: store)
        let file = try makeFile("a.txt")
        _ = drop([file as NSURL], on: model)
        model.selectAll()
        model.actions.removeSelection()
        #expect(model.items.isEmpty && model.selection.isEmpty)
        #expect(store.load().isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func clearingCanBeUndone() {
        let model = ShelfModel(store: store)
        _ = drop(["one" as NSString, "two" as NSString], on: model)
        let before = model.items
        model.clear()
        #expect(model.items.isEmpty && store.load().isEmpty)
        model.undoRemove()
        #expect(model.items == before && store.load() == before)

        model.clear()
        _ = drop(["three" as NSString], on: model)
        #expect(model.undoable == nil)
    }

    @Test func demoNeverWrites() {
        let model = ShelfModel(store: store)
        model.loadDemo()
        #expect(drop(["note" as NSString], on: model))
        #expect(!FileManager.default.fileExists(atPath: store.folder.path))
    }

    @Test func holdsAlwaysBalance() {
        let model = ShelfModel(store: nil), state = NotchState()
        model.actions.state = state
        model.actions.hold(.share)
        model.actions.hold(.share)
        model.actions.hold(.openPanel)
        #expect(state.holds == 2)
        model.setVisible(false)
        #expect(state.holds == 1)
        model.actions.release(.share)
        model.actions.release(.openPanel)
        #expect(state.holds == 0)
    }
}

@MainActor @Suite struct MirrorTests {
    private final class FakeCamera: MirrorCamera {
        let session = AVCaptureSession()
        var onEvent: ((CameraEvent) -> Void)?
        var isRunning = false
        var starts: [String?] = []
        var completions: [@MainActor (Result<CameraFeed, CameraProblem>) -> Void] = []

        func start(preferred: String?, completion: @escaping @MainActor (Result<CameraFeed, CameraProblem>) -> Void) {
            isRunning = true
            starts.append(preferred)
            completions.append(completion)
        }
        func stop() { isRunning = false }
    }

    private let camera = FakeCamera()
    private let feed: CameraFeed = {
        let options = [CameraOption(id: "a", name: "Built in", isBuiltIn: true), CameraOption(id: "b", name: "Desk", isBuiltIn: false)]
        return CameraFeed(active: options[0], options: options)
    }()

    private func model(_ status: AVAuthorizationStatus = .authorized, request: @escaping @MainActor () async -> Bool = { true }) -> MirrorModel {
        MirrorModel(camera: camera, access: CameraAccess(status: { status }, request: request))
    }

    @Test func staysOffUntilAsked() {
        let model = model()
        model.start()
        model.setVisible(true)
        #expect(model.phase == .off && camera.starts.isEmpty)
    }

    @Test func aStopBeatsALateStart() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        model.turnOff()
        camera.completions[0](.success(feed))
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func hidingStopsTheCamera() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        #expect(model.phase == .live)
        model.setVisible(false)
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func replacingTheViewKeepsTheCameraUsable() {
        let model = model()
        model.setVisible(true)
        model.setVisible(true)
        model.setVisible(false)
        model.turnOn()
        #expect(model.phase == .starting)
        model.setVisible(false)
        #expect(model.phase == .off && !camera.isRunning)
    }

    @Test func hidingDuringThePromptNeverStarts() async {
        var answer: CheckedContinuation<Bool, Never>?
        let model = model(.notDetermined) { await withCheckedContinuation { answer = $0 } }
        model.setVisible(true)
        model.turnOn()
        while answer == nil { await Task.yield() }
        model.setVisible(false)
        answer?.resume(returning: true)
        for _ in 0..<20 { await Task.yield() }
        #expect(model.phase == .off && camera.starts.isEmpty)
    }

    @Test func reportsPermissionAndDisconnect() {
        let denied = model(.denied)
        denied.setVisible(true)
        denied.turnOn()
        #expect(denied.phase == .denied && camera.starts.isEmpty)

        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        camera.onEvent?(.interrupted)
        #expect(model.phase == .interrupted)
        camera.onEvent?(.stopped(.disconnected))
        #expect(model.phase == .problem(.disconnected) && !camera.isRunning)
    }

    @Test func switchingUsesTheNextCamera() {
        let model = model()
        model.setVisible(true)
        model.turnOn()
        camera.completions[0](.success(feed))
        model.switchCamera()
        #expect(camera.starts == [nil, "b"])
        #expect(CameraOption.builtInFirst(feed.options.reversed()).map(\.id) == ["a", "b"])
    }
}
