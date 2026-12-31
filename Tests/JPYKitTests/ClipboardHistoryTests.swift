import AppKit
import CoreImage
import SwiftUI
import os
import Testing
import UniformTypeIdentifiers
@testable import JPYKit

private let app = ClipboardSource(bundleID: "com.example.editor", name: "Editor")
private let remote = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")

private func entry(_ text: String, minutesAgo: Double = 0) -> ClipboardEntry {
    ClipboardReader.entry(for: .string(text, rich: []), source: app, date: .now.addingTimeInterval(-minutesAgo * 60))!
}

@Suite struct ClipboardSequenceTests {
    private let items = [entry("three").item, entry("two", minutesAgo: 1).item, entry("one", minutesAgo: 2).item]

    @Test func eachPressTakesTheNextOlderCopy() {
        var sequence = ClipboardSequence()
        let start = Date.now
        let steps = (0..<4).map { sequence.step(through: items, now: start.addingTimeInterval(Double($0) * 50)) }
        #expect(steps.map { $0?.item.text } == ["three", "two", "one", nil])
        #expect(steps.map { $0?.next?.text } == ["two", "one", nil, nil])
    }

    @Test func startsOverAfterAMinuteOrANewCopy() {
        var sequence = ClipboardSequence()
        let start = Date.now
        _ = sequence.step(through: items, now: start)
        #expect(sequence.step(through: items, now: start.addingTimeInterval(61))?.item.text == "three")
        #expect(sequence.step(through: items, now: start.addingTimeInterval(62))?.item.text == "two")
        sequence.reset()
        #expect(sequence.step(through: items, now: start.addingTimeInterval(63))?.item.text == "three")
    }

    @Test func skipsWhatWasDeletedAndIgnoresUse() {
        var sequence = ClipboardSequence(), used = items
        used[2].used = .now
        used.swapAt(0, 2)
        #expect(sequence.step(through: used, now: .now)?.item.text == "three")
        #expect(sequence.step(through: used.filter { $0.text != "two" }, now: .now)?.item.text == "one")
    }

    @Test func noticeNamesBothAndStaysShort() {
        let long = entry("Thanks for the quick turnaround").item
        let first = ClipboardSequence.Step(item: long, next: items[1]).notice, last = ClipboardSequence.Step(item: items[1], next: nil).notice
        #expect([first.leading, first.text] == ["Thanks for the…", "Next: two"])
        #expect([last.leading, last.text] == ["two", "Last one"])
    }
}

@MainActor @Suite(.serialized) final class ClipboardHistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-clipboard-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private let preferences = Preferences(defaults: nil)
    private var closed = 0

    init() {
        // Return copies, so no test touches the real clipboard or presses a key.
        preferences.values.pastesDirectly = false
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private var paster: Paster { Paster(preferences: preferences) { [weak self] in self?.closed += 1 } }

    private func started() async -> ClipboardModel {
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: pasteboard, readingLimit: pictureLimit, playSound: {})
        model.start()
        await model.loaded()
        return model
    }

    private func reopened(_ model: ClipboardModel) async -> ClipboardModel {
        model.finish()
        model.stop()
        return await started()
    }

    private func put(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func copy(_ texts: String..., on model: ClipboardModel) {
        for text in texts { put(text); model.checkNow() }
    }

    private func picture(_ type: NSBitmapImageRep.FileType, draw: @escaping (CGRect) -> Void = { _ in }) -> Data {
        let image = NSImage(size: CGSize(width: 400, height: 400), flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            draw(rect)
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: type, properties: [:])!
    }

    // MARK: Nothing is lost

    @Test func quickCopiesInARowAreAllKept() async throws {
        let model = await started()
        let texts = (0..<8).map { "quick \($0)" }
        // Left to the timer. A fixed pace would test how busy the machine is.
        for (index, text) in texts.enumerated() {
            put(text)
            try await eventually("copy \(index)") { model.items.count == index + 1 }
        }
        #expect(model.items.map(\.text) == texts.reversed())
        model.stop()
    }

    @Test func contentThatComesAfterTheChangeIsKept() async {
        let model = await started()
        pasteboard.clearContents()
        model.checkNow()
        #expect(model.items.isEmpty)
        pasteboard.setString("written a moment later", forType: .string)
        model.checkNow()
        #expect(model.items.map(\.text) == ["written a moment later"])
        model.checkNow()
        #expect(model.items.count == 1)
        model.stop()
    }

    @Test func aCopyFromAnotherDeviceMayArriveLate() async {
        let model = await started()
        copy("local", on: model)
        pasteboard.clearContents()
        pasteboard.setData(Data(), forType: remote)
        for _ in 0..<5 { model.checkNow() }
        #expect(model.items.count == 1)
        pasteboard.setString("from the phone", forType: .string)
        model.checkNow()
        #expect(model.items.map(\.text) == ["from the phone", "local"])
        #expect(model.items[0].source == .otherDevice)
        model.stop()
    }

    @Test func copiesWhileTheHistoryIsOpenAppearWithoutMovingTheSelection() async {
        let model = await started()
        copy("first", on: model)
        put("just before opening")
        model.browserOpened()
        #expect(model.finder.selected?.text == "just before opening")
        model.finder.move(by: 1)
        model.perform(.name, with: paster)
        model.finder.draft = "My name"
        copy("while open", on: model)
        #expect(model.items.count == 3 && model.finder.selected?.text == "first")
        #expect(model.finder.draft == "My name")
        model.perform(.use, with: paster)
        #expect(model.items.last?.name == "My name")
        model.stop()
    }

    @Test func usingAnOldCopyDoesNotSwallowANewOne() async throws {
        let model = await started()
        copy("old", on: model)
        put("new, not seen yet")
        model.run(.use, on: model.items[0], with: paster)
        try await eventually("copied") { self.closed == 1 }
        #expect(pasteboard.string(forType: .string) == "old")
        #expect(model.items.map(\.text) == ["new, not seen yet", "old"])
        model.stop()
    }

    @Test func veryLargeTextIsKeptWhole() async {
        let model = await started()
        let text = String(repeating: "All of this has to come back. ", count: 400_000)
        put(text)
        await model.caughtUp()
        #expect(model.items.first?.isTruncated == true && !model.wasTooLarge)
        let again = await reopened(model)
        #expect(await again.payload(for: again.items[0]).text == text)
        again.stop()
    }

    @Test func whatDoesNotFitIsSaid() async {
        let model = await started()
        pasteboard.clearContents()
        pasteboard.setData(Data(repeating: 120, count: 50_000_001), forType: .string)
        model.checkNow()
        #expect(model.items.isEmpty && model.wasTooLarge)
        copy("small", on: model)
        #expect(model.items.count == 1 && !model.wasTooLarge)
        model.stop()
    }

    @Test func aLongBlankCopyDoesNotHoldUpTheApp() async {
        let model = await started()
        put(String(repeating: " \n", count: 4_000_000))
        #expect(ContinuousClock().measure { for _ in 0..<5 { model.checkNow() } } < .seconds(2))
        #expect(model.items.isEmpty && !model.wasTooLarge)
        copy("\n\u{A0} ", "after it", on: model)
        #expect(model.items.map(\.text) == ["after it"])
        model.stop()
    }

    /// One flat colour, so the file is tiny and only unpacking it is not.
    private func huge(_ side: Int, _ type: UTType) throws -> Data {
        let rowBytes = (side + 7) / 8, pixels = try #require(CGDataProvider(data: Data(count: rowBytes * side) as CFData))
        let picture = CGImage(width: side, height: side, bitsPerComponent: 1, bitsPerPixel: 1, bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: [], provider: pixels, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        let data = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil))
        let packed = [kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFCompression: 5]] as CFDictionary
        CGImageDestinationAddImage(file, try #require(picture), packed)
        #expect(CGImageDestinationFinalize(file))
        return data as Data
    }

    @Test func aSmallFileWithAHugePictureIsReadSmaller() throws {
        let file = folder.appending(path: "huge.png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try huge(11_000, .png).write(to: file)
        let smaller = try #require(ClipboardImageReader.shrunk(file))
        #expect(smaller.width <= 10_000 && smaller.width > 9_000)
        try picture(.png).write(to: file)
        #expect(ClipboardImageReader.shrunk(file) == nil)
    }

    @Test func aHugePictureIsKeptAsItCame() throws {
        let data = try huge(14_500, .tiff)
        let entry = try #require(ClipboardReader.entry(for: .image(data, type: UTType.tiff.identifier), source: .unknown, date: .now))
        #expect(entry.payload.image == data && entry.item.image?.hasSuffix(".tiff") == true)
        #expect(entry.item.width == 14_500)
    }

    @Test func aCopyWithManyTypesKeepsEveryStyledVersion() async throws {
        let model = await started()
        let rtf = try NSAttributedString(string: "Total 12").data(from: NSRange(location: 0, length: 8), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        let html = Data("<table><tr><td>Total</td><td>12</td></tr></table>".utf8)
        pasteboard.clearContents()
        for number in 0..<20 { pasteboard.setData(Data([1]), forType: .init("com.example.private-\(number)")) }
        pasteboard.setData(picture(.png), forType: .png)
        pasteboard.setData(html, forType: .html)
        pasteboard.setData(rtf, forType: .rtf)
        pasteboard.setString("Total\t12", forType: .string)
        model.checkNow()
        #expect(model.items.map(\.kind) == [.text])
        let again = await reopened(model)
        let payload = await again.payload(for: again.items[0])
        pasteboard.clearContents()
        ClipboardWriter.write(again.items[0], payload, to: pasteboard)
        #expect(pasteboard.data(forType: .rtf) == rtf && pasteboard.data(forType: .html) == html && pasteboard.string(forType: .string) == "Total\t12")
        again.stop()
    }

    @Test func copiesThatCouldNotBeSavedAreSavedLater() async throws {
        let parent = folder.appending(path: "blocked")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data().write(to: parent)
        let store = ClipboardStore(folder: parent.appending(path: "clipboard"))
        let long = entry(String(repeating: "long ", count: 10_000))
        store.save([long])
        #expect(await store.payload(for: long.item) == long.payload, "still whole while it is only in memory")
        try FileManager.default.removeItem(at: parent)
        store.save([entry("second")])
        #expect(try await store.load().count == 2)
    }

    @Test func copyingAgainWhileDeletingKeepsTheCopy() async throws {
        let model = await started()
        copy("same", on: model)
        model.browserOpened()
        model.delete(model.items[0])
        copy("same", on: model)
        try await eventually("deleted") { !model.deleted.isEmpty }
        #expect(model.items.count == 1)
        let again = await reopened(model)
        #expect(again.items.map(\.text) == ["same"])
        again.stop()
    }

    // MARK: Pictures

    @Test(arguments: [NSBitmapImageRep.FileType.tiff, .jpeg])
    func picturesPasteAsPNGAndTIFFWhateverTheyWere(type: NSBitmapImageRep.FileType) async throws {
        let model = await started()
        pasteboard.clearContents()
        pasteboard.setData(picture(type), forType: type == .tiff ? .tiff : .init("public.jpeg"))
        await model.caughtUp()
        let item = try #require(model.items.first)
        model.run(.use, on: item, with: paster)
        try await eventually("copied") { self.closed == 1 }
        for wanted in [NSPasteboard.PasteboardType.png, .tiff] {
            let data = try #require(pasteboard.data(forType: wanted))
            #expect(NSBitmapImageRep(data: data)?.pixelsWide == item.width)
        }
        #expect(pasteboard.data(forType: .png)?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
        model.checkNow()
        #expect(model.items.count == 1)
        model.stop()
    }

    @Test func aCodeNamesTheSiteItLeadsTo() throws {
        var item = ClipboardItem(id: "code", kind: .image, text: "", source: app, date: .now)
        item.code = "https://accounts.example.com@other.example/sign-in"
        #expect(ShelfLink(url: try #require(item.address)).host == "other.example")
        item.code = "ftp://other.example"
        #expect(item.address == nil)
    }

    @Test func readsTheAddressInAQRCode() async throws {
        let model = await started()
        let address = "https://example.com/menu?table=4"
        let filter = try #require(CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(address.utf8)]))
        let code = NSCIImageRep(ciImage: try #require(filter.outputImage).transformed(by: .init(scaleX: 8, y: 8)))
        pasteboard.clearContents()
        pasteboard.setData(picture(.png) { _ in code.draw(in: CGRect(x: 60, y: 60, width: 280, height: 280)) }, forType: .png)
        await model.caughtUp()
        await model.picturesRead()
        // Vision stalls for minutes on some of GitHub's machines, which have no graphics chip. A Mac has no such excuse.
        if ProcessInfo.processInfo.environment["CI"] != nil, model.items.first?.code == "" { return print("Vision did not read the code on this machine") }
        #expect(model.items[0].code == address && model.items[0].address?.absoluteString == address)
        #expect(model.actions(for: model.items[0]).joined().map(\.command).contains(.copyCode))
        model.run(.copyCode, on: model.items[0], with: paster)
        try await eventually("copied") { self.closed == 1 }
        #expect(pasteboard.string(forType: .string) == address)
        let again = await reopened(model)
        #expect(again.items[0].code == address && ClipboardRanking.matches("menu", in: again.items).count == 1)
        again.stop()
    }

    @Test func aStalledPictureHoldsUpNothing() async {
        let queue = DispatchQueue(label: "test.pictures"), stalled = DispatchSemaphore(value: 0), ranLate = OSAllocatedUnfairLock(initialState: false)
        let stopped = OSAllocatedUnfairLock(initialState: false)
        let first = await ClipboardImageReader.within(.milliseconds(50), on: queue, stop: { stopped.withLock { $0 = true } }) { stalled.wait(); return "late" }
        #expect(first == nil)
        let second = await ClipboardImageReader.within(.milliseconds(50), on: queue) { ranLate.withLock { $0 = true } }
        #expect(second == nil && stopped.withLock { $0 })
        stalled.signal()
        #expect(await ClipboardImageReader.within(.seconds(30), on: queue) { "read" } == "read", "Works again once the stall ends")
        #expect(!ranLate.withLock { $0 }, "Nobody waits for this one any more")
    }

    // MARK: Changing

    @Test func largeCopyCannotComeBackAfterClearing() async {
        let model = await started()
        defer { model.stop() }
        copy(String(repeating: "a", count: 200_001), String(repeating: "b", count: 200_001), on: model)
        model.clear(keepsPinned: false)
        await model.caughtUp()
        #expect(model.items.count == 0)

        let again = await reopened(model)
        defer { again.stop() }
        #expect(again.items.count == 0)
    }

    @Test func aDeleteJustBeforeQuittingIsDone() async throws {
        let model = await started()
        defer { model.stop() }
        copy("secret", "kept", on: model)
        model.browserOpened()
        model.delete(try #require(model.items.last))
        model.finish()
        // Without a pause, as the app is gone after this.
        let left = try SQLiteDatabase(path: folder.appending(path: "history.sqlite").path).query("SELECT text FROM items") { $0.text(0) }
        #expect(left == ["kept"])
    }

    @Test func aLargeCopyJustBeforeQuittingIsKept() async {
        let model = await started(), large = String(repeating: "a", count: 200_001)
        copy(large, on: model)
        let again = await reopened(model)
        defer { again.stop() }
        #expect(again.items.map(\.bytes) == [large.utf8.count])
    }

    @Test func nothingDeletedStaysInMemoryOnceTheHistoryIsClosed() async throws {
        let model = await started()
        defer { model.stop() }
        copy("three", "two", "one", on: model)
        model.browserOpened()
        model.delete(try #require(model.items.first))
        model.browserClosed()
        // From the tile, which has no undo.
        model.delete(try #require(model.items.first))
        _ = await model.payload(for: try #require(model.items.first))
        for _ in 1...20 { await Task.yield() }
        #expect(model.items.map(\.text) == ["three"] && model.deleted.isEmpty)
    }

    @Test func choosingAKindLeavesTheActionsOfAnotherCopy() async throws {
        let model = await started()
        defer { model.stop() }
        copy("https://example.com", "some words", on: model)
        model.browserOpened()
        model.perform(.actions, with: paster)
        #expect(model.finder.subject?.text == "some words")
        // A click on Links. The list then stands on another copy than the actions.
        model.finder.filter = .links
        #expect(model.finder.pane == .preview && model.finder.selected?.text == "https://example.com")
    }

    @Test func deletesARecentSpanAndBringsItBack() async throws {
        let model = await started()
        for (text, minutes) in [("a", 1.0), ("b", 10), ("c", 40), ("d", 3000), ("pin", 2)] { model.keep(entry(text, minutesAgo: minutes)) }
        model.togglePin(try #require(model.items.first { $0.text == "pin" }))
        #expect(model.recent(.fiveMinutes).map(\.text) == ["a"])
        #expect(model.recent(.quarter).map(\.text) == ["a", "b"])
        model.browserOpened()
        model.perform(.deleteRecent(.hour), with: paster)
        #expect(model.items.map(\.text) == ["pin", "d"])
        try await eventually("deleted") { !model.deleted.isEmpty }
        model.perform(.delete, with: paster)
        try await eventually("deleted") { model.deleted.count == 2 }
        model.perform(.undo, with: paster)
        model.perform(.undo, with: paster)
        #expect(model.items.map(\.text) == ["a", "pin", "b", "c", "d"])
        let again = await reopened(model)
        #expect(again.items.map(\.text) == ["a", "pin", "b", "c", "d"] && again.items[1].isPinned)
        again.stop()
    }

    @Test func todayStartsAtMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Oslo"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(ClipboardSpan.today.start(before: now, calendar: calendar) == calendar.startOfDay(for: now))
    }

    @Test func aNameIsShownFoundAndKept() async {
        let model = await started()
        copy("NO12 3456 7890 123", on: model)
        model.rename(model.items[0], to: "  Bank account ")
        #expect(model.items[0].title == "Bank account")
        #expect(ClipboardRanking.matches("bank", in: model.items).count == 1 && ClipboardRanking.matches("3456", in: model.items).count == 1)
        copy("NO12 3456 7890 123", on: model)
        let again = await reopened(model)
        #expect(again.items[0].name == "Bank account")
        again.rename(again.items[0], to: " ")
        #expect(again.items[0].title == "NO12 3456 7890 123")
        again.stop()
    }

    @Test func editedTextIsUsedAndTheOriginalStays() async throws {
        let model = await started()
        copy("Hello Sam", on: model)
        model.browserOpened()
        model.perform(.edit, with: paster)
        try await eventually("editing") { model.finder.pane == .edit }
        #expect(model.finder.draft == "Hello Sam")
        model.finder.draft = "Hello Kim"
        model.perform(.use, with: paster)
        try await eventually("copied") { self.closed == 1 }
        #expect(pasteboard.string(forType: .string) == "Hello Kim")
        #expect(model.items.map(\.text) == ["Hello Kim", "Hello Sam"] && model.finder.pane == .preview)
        model.stop()
    }

    @Test func savesASnippetWithTheWholeText() async throws {
        let model = await started()
        let long = String(repeating: "Terms and conditions. ", count: 2000)
        var saved: [String] = []
        model.saveSnippet = { saved += [$0, $1]; return true }
        copy(long, on: model)
        model.browserOpened()
        model.perform(.snippet, with: paster)
        model.finder.draft = "Terms"
        model.perform(.use, with: paster)
        try await eventually("saved") { model.message == "Saved for Search" }
        #expect(saved == ["Terms", long] && closed == 0)
        model.stop()
    }

    @Test func searchTakesASnippetOnce() {
        let quick = QuickModel(preferences: preferences, folder: folder)
        #expect(quick.addSnippet(name: "Hi", text: "Hello") && quick.addSnippet(name: "Hi again", text: "Hello"))
        #expect(quick.snippets.map(\.name) == ["Hi"])
    }

    @Test func aSavedCopyPastesAsItWasCopied() throws {
        let quick = QuickModel(preferences: preferences, folder: folder), text = "{date} is {clipboard} at {time}"
        quick.save(Snippet(name: "Typed", text: text))
        #expect(quick.addSnippet(name: "Copied", text: text) && quick.addSnippet(name: "Again", text: text))
        #expect(quick.snippets.map(\.name) == ["Typed", "Copied"])
        let saved = try JSONDecoder().decode([Snippet].self, from: Data(contentsOf: folder.appending(path: "snippets.json")))
        #expect(saved[1].expanded(from: .init { _ in Issue.record("read"); return "secret" }).text == text)
        #expect(saved[0].expanded(from: .init { _ in "x" }).text.contains(" is x at "))
        let older = #"[{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"n","keyword":"","text":"{clipboard}"}]"#
        #expect(try JSONDecoder().decode([Snippet].self, from: Data(older.utf8))[0].expanded(from: .init { _ in "x" }).text == "x")
    }

    @Test func usedCopiesMoveUpOnlyWhenAskedFor() async throws {
        let model = await started()
        for (text, minutes) in [("new", 1.0), ("old", 200)] { model.keep(entry(text, minutesAgo: minutes)) }
        model.run(.use, on: model.items[1], with: paster)
        try await eventually("copied") { self.closed == 1 }
        #expect(model.items.map(\.text) == ["new", "old"])
        preferences.values.clipboardOptions.movesUsed = true
        model.run(.use, on: model.items[1], with: paster)
        try await eventually("copied") { self.closed == 2 }
        #expect(model.items.map(\.text) == ["old", "new"])
        #expect(model.recent(.hour).map(\.text) == ["new"], "using an old copy does not make it a recent one")
        let again = await reopened(model)
        #expect(again.items.map(\.text) == ["old", "new"])
        preferences.values.clipboardOptions.movesUsed = false
        try await eventually("back in order") { again.items.map(\.text) == ["new", "old"] }
        again.stop()
    }

    /// Pressed faster than an app can paste. The text view reads the pasteboard a moment after the keys, as other apps do.
    @Test func copiesPastedOneAfterAnotherArriveInOrder() async throws {
        let model = await started()
        model.isTrusted = { true }
        copy("one ", "two ", "three ", on: model)
        let text = NSTextView(frame: CGRect(x: 0, y: 0, width: 200, height: 100)), pasteboard = pasteboard
        let front = Paster.Front(app: { 1 }, canPaste: { true }, pasteboard: { pasteboard }, isAccepted: { true }, pressKeys: {
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                text.readSelection(from: pasteboard, type: .string)
            }
        })
        var notices: [String] = []
        for _ in 1...4 { model.pasteNext(with: Paster(preferences: preferences, front: front) {}) { notices.append($0.text) } }
        try await eventually("all pasted") { notices.count == 4 }
        #expect(text.string == "three two one " && notices == ["Next: two", "Next: one", "Last one", "No older copies"], "\(text.string), \(notices)")
        #expect(model.items.count == 3, "Its own pastes are no new copies")
        model.stop()
    }

    /// macOS 27.3: allowed in general, and refused by this app at the last moment.
    @Test func aRefusingAppGetsNoKeysAndNoLie() async throws {
        let before = Paster.onlyCopied, pasteboard = pasteboard
        defer { Paster.onlyCopied = before }
        preferences.values.pastesDirectly = true
        var pressed = 0, told = 0
        let front = Paster.Front(app: { 1 }, canPaste: { true }, pasteboard: { pasteboard }, isAccepted: {
            // Set here, because other tests share it.
            Paster.onlyCopied = { told += 1 }
            return false
        }, pressKeys: { pressed += 1 })
        Paster(preferences: preferences, front: front) {}.paste { $0.setString("mine", forType: .string) }
        try await eventually("told") { told == 1 }
        #expect(pressed == 0 && pasteboard.string(forType: .string) == "mine")
    }

    /// Somebody looks into another app while the copy loads, during the short wait before the keys, or while macOS is asked.
    @Test(arguments: ["loading", "waiting", "asking"]) func anotherAppInFrontGetsNoKeys(moment: String) async throws {
        let before = Paster.onlyCopied, pasteboard = pasteboard, model = await started()
        defer { Paster.onlyCopied = before; model.stop() }
        copy("mine", on: model)
        var app: pid_t = 1, pressed = 0, ended = 0
        let front = Paster.Front(app: { app }, canPaste: {
            Paster.onlyCopied = { ended += 1 }
            if moment == "waiting" { app = 2 }
            return true
        }, pasteboard: { pasteboard }, isAccepted: {
            if moment == "asking" { app = 2 }
            return true
        }, pressKeys: { pressed += 1; ended += 1 })
        model.press(try #require(model.items.first), plain: true, with: Paster(preferences: preferences, front: front) {})
        if moment == "loading" { app = 2 }
        try await eventually("an end") { ended == 1 }
        #expect(pressed == 0 && pasteboard.string(forType: .string) == "mine")
    }

    /// Chosen in a window of jpy, which hands over to the app behind it.
    @Test func jpyItselfMayGiveWay() async {
        let pasteboard = pasteboard
        var app = getpid(), pressed = 0
        let front = Paster.Front(app: { app }, canPaste: { true }, pasteboard: { pasteboard }, isAccepted: { true }, pressKeys: { pressed += 1 })
        preferences.values.pastesDirectly = true
        let isPasted = await Paster(preferences: preferences, front: front) { app = 1 }.paste { $0.setString("mine", forType: .string) }.value
        #expect(isPasted && pressed == 1)
    }

    @Test func aRefusedPasteInTheSequenceIsNotCalledPasted() async throws {
        let before = Paster.onlyCopied, pasteboard = pasteboard, model = await started()
        defer { Paster.onlyCopied = before; model.stop() }
        model.isTrusted = { true }
        copy("one", "two", on: model)
        let front = Paster.Front(app: { 1 }, canPaste: { true }, pasteboard: { pasteboard }, isAccepted: { false }, pressKeys: {})
        var notices: [HUDEvent] = []
        var sequence = ClipboardSequence()
        let first = sequence.step(through: model.items, now: .now), expected = try #require(first)
        model.pasteNext(with: Paster(preferences: preferences, front: front) {}) { notices.append($0) }
        try await eventually("told") { !notices.isEmpty }
        #expect(notices == [expected.copied] && expected.copied != expected.notice)
    }

    /// The tile says "Pasted" for a click only when it does something.
    @Test func aSecondQuickClickIsNotCalledPasted() async throws {
        let model = await started()
        copy("one", "two", on: model)
        preferences.values.pastesDirectly = false
        #expect(model.paste(model.items[0], with: paster))
        #expect(!model.paste(model.items[1], with: paster), "The first is still on its way")
        try await eventually("copied") { self.closed == 1 }
        #expect(pasteboard.string(forType: .string) == "two")
        #expect(model.paste(model.items[1], with: paster))
        try await eventually("copied") { self.closed == 2 }
        model.stop()
    }

    @Test func aNewCopyStartsTheSequenceOver() async {
        let model = await started()
        model.keep(entry("one", minutesAgo: 2))
        model.keep(entry("two", minutesAgo: 1))
        #expect(model.sequence.step(through: model.items, now: .now)?.item.text == "two")
        copy("three", on: model)
        #expect(model.sequence.step(through: model.items, now: .now)?.item.text == "three")
        #expect(model.sequence.step(through: model.items, now: .now)?.item.text == "two")
        model.stop()
    }

    // MARK: Keyboard

    /// The everyday path in the real views, in a window that is never shown: type two letters, press Return.
    @Test func typingAndReturnNeedNoPointer() async throws {
        let model = await started()
        copy("Harbour Street 14", "Meeting at noon", "Something else", on: model)
        TestWindows.refusesOtherProcesses
        let view = NSHostingView(rootView: ClipboardBrowser(model: model, paster: paster).frame(width: 612, height: 372))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 612, height: 372), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        func editor() -> NSTextView? { window.firstResponder as? NSTextView }
        try await eventually("the search field has the keyboard") { editor() != nil }

        model.perform(.name, with: paster)
        try await eventually("the name field has the keyboard") { model.finder.pane == .name && editor() != nil }
        #expect(model.finder.escape())
        try await eventually("search again") { editor()?.isFieldEditor == true && editor()?.string.isEmpty == true }
        model.perform(.edit, with: paster)
        try await eventually("the editor has the keyboard") { editor() is ClipboardEditor.EditorView }
        #expect(editor()?.string == "Something else")
        #expect(model.finder.escape())
        try await eventually("search again") { editor()?.isFieldEditor == true }

        editor()?.insertText("ha", replacementRange: NSRange(location: NSNotFound, length: 0))
        await model.finder.settled()
        #expect(model.finder.query == "ha" && model.finder.selected?.text == "Harbour Street 14")
        editor()?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try await eventually("used and closed") { self.closed == 1 }
        #expect(pasteboard.string(forType: .string) == "Harbour Street 14")
        window.contentView = nil
        model.stop()
    }

    @Test func actionListRunsWithArrowsAndReturn() async throws {
        let model = await started()
        copy("one", "two", on: model)
        model.browserOpened()
        model.perform(.actions, with: paster)
        let actions = model.actions(for: model.items[0]).flatMap { $0 }
        for _ in 0..<(try #require(actions.firstIndex { $0.command == .pin })) { model.perform(.move(1), with: paster) }
        model.perform(.use, with: paster)
        #expect(model.items[0].isPinned && model.finder.pane == .preview)
        model.perform(.actions, with: paster)
        model.finder.query = "o"
        #expect(model.finder.pane == .preview, "typing goes back to searching")
        model.stop()
    }

    @Test func newKeys() {
        #expect(ClipboardCommand(shortcut: "\r", keyCode: 36, modifiers: .command) == .useOther)
        #expect(ClipboardCommand(shortcut: "k", keyCode: 40, modifiers: .command) == .actions)
        preferences.values.clipboardOptions.pasteNextShortcut = HotKey(keyCode: 9, modifiers: [.command, .option])
        #expect(preferences.values.namedShortcuts(except: .quick).map(\.name).contains("Paste one after another"))
        #expect(PreferenceValues().clipboardOptions.pasteNextShortcut == nil)
        #expect(Preferences.decode(Preferences.encode(preferences.values)).clipboardOptions == preferences.values.clipboardOptions)
    }

    /// Set once the history is on screen, because opening it starts fresh.
    static let screens: [Screen] = [
        screen("actions") { $0.finder.show(.actions, for: $0.items[2]) },
        screen("edit") { $0.finder.show(.edit, for: $0.items[0], draft: "Text") },
        screen("name") { $0.finder.show(.name, for: $0.items[0]) },
        screen("snippet") { $0.finder.show(.snippet, for: $0.items[0], draft: "Text") },
        screen("history off") { $0.preferences.values.clipboardOptions.keepsHistory = false },
    ]

    private static func screen(_ name: String, _ change: @escaping @MainActor (ClipboardModel) -> Void) -> Screen {
        .panel(name, height: 440) { services in
            services.state.tall = .clipboard
            RunLoop.main.perform { MainActor.assumeIsolated { change(services.clipboard) } }
        }
    }

    @Test(arguments: screens) func everyStateHasNamesAndLargeTargets(_ screen: Screen) {
        let items = screen.items()
        #expect(items.count > 3)
        #expect(items.filter(\.lacksName).isEmpty, "\(items.filter(\.lacksName).map { "\($0.role) \($0.frame)" })")
        let small = items.filter { $0.role == "AXButton" && min($0.frame.width, $0.frame.height) < 23.5 }
        #expect(small.isEmpty, "\(small.map { "\($0.label) \($0.frame.size)" })")
        switch screen.name {
        case "actions":
            #expect(items.contains { $0.label == "Paste its text" || $0.label == "Copy its text" })
            #expect(items.contains { $0.label == "Delete the last 5 minutes, 1 copy" })
        case "edit": #expect(items.contains { $0.role == "AXTextArea" && $0.label == "Text to edit" })
        case "name": #expect(items.contains { $0.role == "AXTextField" && $0.label == "Name this copy" })
        default: break
        }
    }
}
