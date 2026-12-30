import AppKit
import Testing
@testable import JPYKit

/// Hands out its content only when asked, as another device does.
private final class SlowProvider: NSObject, NSPasteboardItemDataProvider {
    let delay: TimeInterval
    private(set) var asked: [NSPasteboard.PasteboardType] = []

    init(delay: TimeInterval) { self.delay = delay }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        asked.append(type)
        Thread.sleep(forTimeInterval: delay)
        item.setData(Data("late".utf8), forType: type)
    }
}

@MainActor @Suite(.serialized) final class ClipboardAccessTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-clipboard-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private let preferences = Preferences(defaults: nil)

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private func started() async -> ClipboardModel {
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: pasteboard, playSound: {})
        model.start()
        await model.loaded()
        return model
    }

    private func offer(_ types: [NSPasteboard.PasteboardType], from provider: SlowProvider) {
        let item = NSPasteboardItem()
        item.setData(Data(), forType: .init("com.apple.is-remote-clipboard"))
        item.setDataProvider(provider, forTypes: types)
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
    }

    // MARK: The first copies

    private func copy(_ text: String, on model: ClipboardModel) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        model.checkNow()
    }

    @Test func keepsNothingUntilWelcomeSaidSo() async {
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: pasteboard, playSound: {})
        model.isWaiting = true
        model.start()
        await model.loaded()
        copy("before", on: model)
        #expect(!model.isWatching && model.items.isEmpty)
        model.isWaiting = false
        copy("after", on: model)
        #expect(model.items.map(\.text) == ["after"])
        model.stop()
    }

    @Test func historyDisabledDuringLoadStaysOff() async {
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: pasteboard, playSound: {})
        model.start()
        defer { model.stop() }
        model.isWaiting = true
        await model.loaded()
        copy("before consent", on: model)
        #expect(!model.isWatching && model.items.isEmpty)
    }

    @Test func saysOnceThatMacOSBlocksCopies() async {
        let model = await started()
        var warnings = 0
        model.warnBlocked = { warnings += 1 }
        copy("first", on: model)
        model.isAllowed = { _ in false }
        copy("second", on: model)
        copy("third", on: model)
        #expect(warnings == 1 && model.isBlocked && model.items.map(\.text) == ["first"])
        model.stop()
    }

    // MARK: The real clipboard

    @Test func testsCannotReachTheRealClipboard() async {
        #expect(!Clipboard.isLive)
        #if compiler(>=6.2)
        // On a very busy Mac the other process was sometimes reported as ending well. Without the lock it would be every time.
        var isRefused = false
        for _ in 0..<5 where !isRefused {
            await withKnownIssue("Reported wrongly", isIntermittent: true) {
                isRefused = await #expect(processExitsWith: .failure) { _ = Clipboard.general } != nil
            }
        }
        #expect(isRefused)
        #endif
    }

    /// A new `NSPasteboard.general` anywhere else would skip both the lock above and the history.
    @Test func onlyOneFileNamesTheRealClipboard() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let files = try ["Sources", "Tests"].flatMap { folder in
            try #require(FileManager.default.enumerator(at: root.appending(path: folder), includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
        }.filter { $0.pathExtension == "swift" && !["Clipboard.swift", "ClipboardAccessTests.swift"].contains($0.lastPathComponent) }
        #expect(files.count > 100)
        let direct = #/NSPasteboard\.general\b|NSPasteboard\??\s*=\s*\.general\b/#
        let found = try files.filter { file in
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.contains("NSPasteboard") && text.contains(direct)
        }
        #expect(found.map(\.lastPathComponent) == [])
    }

    // MARK: Writing

    @Test func theHistoryLooksBeforeAnythingIsReplaced() async {
        let model = await started()
        pasteboard.clearContents()
        pasteboard.setString("copied a moment ago", forType: .string)
        Clipboard.write(to: pasteboard) { $0.setString("a colour", forType: .string) }
        model.checkNow()
        #expect(model.items.map(\.text) == ["a colour", "copied a moment ago"])

        Clipboard.write(to: pasteboard, isOwn: true) { $0.setString("from Search", forType: .string) }
        model.checkNow()
        #expect(model.items.count == 2)
        #expect(pasteboard.string(forType: .string) == "from Search")

        model.stop()
        #expect(Clipboard.beforeWrite[pasteboard.name] == nil)
    }

    // MARK: Shortcuts

    @Test func eitherShortcutKeepsTheHistoryRunning() {
        var values = PreferenceValues()
        values.pages = []
        values.pinned = []
        values.compactOrder = []
        let key = values.quickShortcut
        values.clipboardShortcut = nil
        values.clipboardOptions.pasteNextShortcut = nil
        #expect(!values.running.contains(.clipboard))
        values.clipboardOptions.pasteNextShortcut = key
        #expect(key != nil && values.running.contains(.clipboard))
        (values.clipboardShortcut, values.clipboardOptions.pasteNextShortcut) = (key, nil)
        #expect(values.running.contains(.clipboard))
    }

    // MARK: Other devices

    @Test func aSlowDeviceIsAskedForNothingMoreOnceTimeIsUp() async {
        let model = await started(), slow = SlowProvider(delay: 0.6)
        offer([.string, .rtf, .html], from: slow)
        model.checkNow()
        #expect(slow.asked == [.string])
        #expect(model.items.map(\.text) == ["late"])
        #expect(model.items.first?.source == .otherDevice)
        model.stop()
    }

    @Test func aFastDeviceKeepsItsStyling() async {
        let model = await started(), fast = SlowProvider(delay: 0)
        offer([.string, .rtf], from: fast)
        model.checkNow()
        #expect(fast.asked == [.string, .rtf])
        #expect(model.items.first?.isRich == true)
        model.stop()
    }

    @Test func aFileOnAnotherDeviceIsNeverFetched() async {
        let model = await started(), device = SlowProvider(delay: 0)
        offer([.fileURL, .string], from: device)
        model.checkNow()
        #expect(device.asked.isEmpty && model.items.isEmpty)
        model.stop()
    }

    @Test func givesUpOnContentThatNeverComesAfterTheWait() {
        var looks = 0
        let watcher = ClipboardWatcher(pasteboard: pasteboard) { _, _ in
            looks += 1
            Thread.sleep(forTimeInterval: 0.3)
            return false
        }
        pasteboard.clearContents()
        for _ in 0..<5 { watcher.check() }
        #expect(looks == 2)
    }
}
