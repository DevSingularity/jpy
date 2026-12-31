import AppKit
import Testing
@testable import JPYKit

/// macOS never lets jpy paste here, so nothing presses a key and nothing is asked.
@MainActor @Suite(.serialized) final class ClipboardPastingTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-pasting-\(UUID().uuidString)")
    private let pasteboard = NSPasteboard.withUniqueName()
    private let preferences = Preferences(defaults: nil)
    private var closed = 0
    private var asked = 0
    private var said: [HUDEvent] = []

    deinit {
        try? FileManager.default.removeItem(at: folder)
        pasteboard.releaseGlobally()
    }

    private var paster: Paster { Paster(preferences: preferences) { [weak self] in self?.closed += 1 } }
    private var offer: ClipboardOptions.PasteOffer { preferences.values.clipboardOptions.pasteOffer }

    private func started(copies: String...) async -> ClipboardModel {
        let model = ClipboardModel(preferences: preferences, folder: folder, pasteboard: pasteboard, playSound: {})
        model.isTrusted = { false }
        model.askForAccess = { [weak self] in self?.asked += 1 }
        model.say = { [weak self] in self?.said.append($0) }
        model.picturesFolder = folder.appending(path: "Pictures")
        model.start()
        await model.loaded()
        for text in copies {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            model.checkNow()
        }
        return model
    }

    private func press(_ command: ClipboardCommand, on model: ClipboardModel) async throws {
        let before = closed
        model.perform(command, with: paster)
        try await eventually("closed") { self.closed == before + 1 }
    }

    private var onPasteboard: String? { pasteboard.string(forType: .string) }

    // MARK: Without permission

    @Test func returnSaysThatCommandVIsStillNeeded() async throws {
        let model = await started(copies: "one", "two")
        model.browserOpened()
        try await press(.pick(1), on: model)
        #expect(onPasteboard == "one")
        #expect(said == [.onlyCopied])
        model.stop()
    }

    @Test func whoeverChoseToCopyIsToldNothingAndOfferedNothing() async throws {
        preferences.values.pastesDirectly = false
        let model = await started(copies: "one")
        for _ in 0..<2 {
            model.browserOpened()
            try await press(.use, on: model)
            model.browserClosed()
        }
        #expect(said.isEmpty && !model.offersPasting && offer == .waiting)
        model.stop()
    }

    @Test func offersOnceAndNeverAgainAfterNo() async throws {
        let model = await started(copies: "one")
        model.browserOpened()
        #expect(!model.offersPasting, "nothing had to be pasted by hand yet")
        try await press(.use, on: model)
        model.browserClosed()
        model.browserOpened()
        #expect(model.offersPasting)
        model.settleOffer()
        try await press(.use, on: model)
        model.browserClosed()
        model.browserOpened()
        #expect(!model.offersPasting && asked == 0)
        // Neither a setup nor a reset brings the question back.
        preferences.values.reset(.clipboard)
        #expect(offer == .settled)
        model.stop()
    }

    @Test func lookingAwayKeepsTheOfferAndUsingACopyEndsIt() async throws {
        let model = await started(copies: "one")
        model.browserOpened()
        try await press(.use, on: model)
        model.browserClosed()
        model.browserOpened()
        model.browserClosed()
        #expect(model.offersPasting)
        model.browserOpened()
        try await press(.use, on: model)
        #expect(offer == .settled)
        model.stop()
    }

    @Test func turningItOnIsNoticedWithoutARestart() async {
        let model = await started(copies: "one")
        preferences.values.clipboardOptions.pasteOffer = .due
        model.turnOnPasting()
        #expect(asked == 1 && !model.offersPasting && model.verbs.use == "Copy")
        // The list changed for another app.
        model.accessChanged()
        #expect(said.isEmpty)
        let redrawn = Flag()
        withObservationTracking { _ = model.verbs } onChange: { redrawn.isSet = true }
        model.isTrusted = { true }
        model.accessChanged()
        model.accessChanged()
        #expect(redrawn.isSet && model.verbs.use == "Paste")
        #expect(said.map(\.text) == ["Pasting is on"])
        model.stop()
    }

    @Test func oneAfterAnotherPutsTheNextCopyReady() async throws {
        let model = await started(copies: "one", "two")
        var notices: [HUDEvent] = [], taken: [String?] = []
        for turn in 1...3 {
            model.pasteNext(with: paster) { notices.append($0) }
            try await eventually("notice \(turn)") { notices.count == turn }
            taken.append(onPasteboard)
        }
        #expect(taken == ["two", "one", "one"])
        #expect(notices.map(\.leading) == ["two", "one", nil])
        #expect(notices.map(\.text) == ["⌘V, then next", "⌘V, last one", "No older copies"])
        model.stop()
    }

    // MARK: Several at once

    @Test func severalAreUsedInTheOrderTheyWereCopied() async throws {
        let model = await started(copies: "one", "two", "three")
        model.browserOpened()
        model.perform(.extend(1), with: paster)
        model.perform(.extend(1), with: paster)
        #expect(model.finder.chosen.map(\.text) == ["one", "two", "three"])
        model.perform(.extend(-1), with: paster)
        #expect(model.finder.chosen.map(\.text) == ["two", "three"])
        try await press(.use, on: model)
        #expect(onPasteboard == "two\nthree" && model.finder.chosen.isEmpty && said == [.onlyCopied])
        model.stop()
    }

    @Test func severalAreDeletedAndComeBackTogether() async throws {
        let model = await started(copies: "one", "two", "three")
        model.browserOpened()
        model.finder.toggle(at: 2)
        #expect(model.finder.chosen.map(\.text) == ["one", "three"])
        // Would act on one of the two only.
        model.perform(.pin, with: paster)
        #expect(model.items.allSatisfy { !$0.isPinned })
        model.perform(.delete, with: paster)
        #expect(model.items.map(\.text) == ["two"] && model.finder.chosen.isEmpty)
        try await eventually("undo") { model.deleted.count == 1 }
        model.perform(.undo, with: paster)
        #expect(model.items.map(\.text) == ["three", "two", "one"])
        model.stop()
    }

    @Test func oneStepAwayFromSeveralIsOneAgain() async {
        let model = await started(copies: "one", "two", "three")
        model.browserOpened()
        for leave in [ClipboardCommand.escape, .move(1), .filter(1)] {
            model.finder.filter = .all
            model.finder.select(at: 0)
            model.finder.choose(to: 1)
            #expect(model.finder.chosen.count == 2)
            model.perform(leave, with: paster)
            #expect(model.finder.chosen.isEmpty && closed == 0)
        }
        model.finder.filter = .all
        model.finder.select(at: 0)
        model.finder.toggle(at: 1)
        model.finder.toggle(at: 0)
        #expect(model.finder.chosen.isEmpty && model.finder.selected?.text == "two")
        model.stop()
    }

    @Test func copiesApartFromEachOtherAreChosenWithTheKeyboard() async throws {
        let model = await started(copies: "one", "two", "three", "four")
        model.browserOpened()
        model.perform(.mark, with: paster)
        #expect(model.finder.chosen.map(\.text) == ["four"])
        model.perform(.move(2), with: paster)
        #expect(model.finder.chosen.map(\.text) == ["four"] && model.finder.selected?.text == "two")
        model.perform(.mark, with: paster)
        // The first one stays while the next is looked for.
        model.finder.query = "one"
        await model.finder.settled()
        model.perform(.mark, with: paster)
        #expect(model.finder.chosen.map(\.text) == ["one", "two", "four"])
        model.perform(.mark, with: paster)
        #expect(model.finder.chosen.map(\.text) == ["two", "four"])
        try await press(.use, on: model)
        #expect(onPasteboard == "two\nfour" && model.finder.chosen.isEmpty)
        model.stop()
    }

    @Test func oneMarkedCopyIsUsedWhereverTheArrowsAre() async throws {
        let model = await started(copies: "one", "two")
        model.browserOpened()
        model.perform(.mark, with: paster)
        model.perform(.move(1), with: paster)
        try await press(.use, on: model)
        #expect(onPasteboard == "two")
        model.browserOpened()
        model.perform(.mark, with: paster)
        model.delete(model.items[0])
        #expect(model.finder.chosen.isEmpty && !model.finder.isMarking, "Nothing is left of it")
        model.perform(.mark, with: paster)
        model.perform(.escape, with: paster)
        #expect(!model.finder.isMarking && closed == 1)
        model.stop()
    }

    @Test func severalBecomeOneTextInAnotherForm() async throws {
        let model = await started(copies: "one", "two")
        model.browserOpened()
        model.perform(.extend(1), with: paster)
        model.perform(.forms, with: paster)
        #expect(model.finder.pane == .forms && model.forms.map(\.text).first == "one, two")
        model.perform(.move(3), with: paster)
        try await press(.use, on: model)
        #expect(onPasteboard == "- one\n- two" && model.finder.pane == .preview)
        model.stop()
    }

    @Test func aLongCopyIsPastedWholeInAnotherForm() async throws {
        let long = String(repeating: "word ", count: 6000) + "END"
        let model = await started(copies: long)
        model.browserOpened()
        model.perform(.forms, with: paster)
        #expect(model.forms.first?.title == "All capitals")
        try await press(.use, on: model)
        #expect(onPasteboard == long.uppercased())
        model.stop()
    }

    @Test func picturesStayFilesUntilTextIsAmongThem() {
        func entry(_ kind: ClipboardItem.Kind, _ text: String, files: [String] = [], found: String? = nil) -> ClipboardEntry {
            ClipboardEntry(item: ClipboardItem(id: text, kind: kind, text: text, files: files, found: found, source: .unknown, date: .now), payload: ClipboardPayload(text: text))
        }
        let words = entry(.image, "a", found: "Total 12"), plain = entry(.image, "b", found: ""), file = entry(.file, "c", files: ["/tmp/c.txt"])
        let picture = { (item: ClipboardItem) in URL(filePath: "/tmp/\(item.id).png") }
        #expect(ClipboardWriter.objects(together: [words, plain, file], pictures: picture).compactMap { ($0 as? NSURL)?.path } == ["/tmp/a.png", "/tmp/b.png", "/tmp/c.txt"])
        let mixed = ClipboardWriter.objects(together: [words, plain, file, entry(.text, "hello")], pictures: picture)
        #expect(mixed.count == 1 && (mixed.first as? NSPasteboardItem)?.string(forType: .string) == "Total 12\n/tmp/c.txt\nhello")
    }

    // MARK: Pictures

    @Test func aPictureIsSavedBesideOneWithTheSameName() async throws {
        let model = await started()
        let image = NSImage(size: CGSize(width: 20, height: 20), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let data = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        pasteboard.clearContents()
        pasteboard.setData(data, forType: .png)
        model.checkNow()
        await model.caughtUp()
        model.rename(try #require(model.items.first), to: "Plan 1/2")
        model.browserOpened()
        let item = try #require(model.items.first)
        await model.savePicture(item)
        await model.savePicture(item)
        let names = try FileManager.default.contentsOfDirectory(atPath: model.picturesFolder.path).sorted()
        #expect(names == ["Plan 1-2 2.png", "Plan 1-2.png"] && model.message == "Saved in Pictures, jpy")
        #expect(try Data(contentsOf: model.picturesFolder.appending(path: "Plan 1-2.png")) == data)
        model.stop()
    }
}

private final class Flag: @unchecked Sendable { var isSet = false }
