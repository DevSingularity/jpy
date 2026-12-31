import AppKit
import CoreText
import Testing
@testable import JPYKit

@Suite struct PrompterScriptTests {
    private func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "jpy-prompter-\(UUID().uuidString)") }

    @MainActor private func model(_ folder: URL, preferences: Preferences? = nil, defaults: UserDefaults? = nil, writer: FakeWriter = FakeWriter()) -> PrompterModel {
        let model = PrompterModel(preferences: preferences ?? Preferences(defaults: nil), directory: folder, defaults: defaults, writer: writer)
        model.start()
        return model
    }

    // MARK: Cues

    /// Cues beside each other, one inside a word, and words before, between and after.
    @Test func cuesInOneParagraphAreFoundInOrder() {
        let text = "One [a] [b c]two th[d]ree [e]" as NSString
        let found = ScriptText.tokens(in: text).map { text.substring(with: $0.range).trimmingCharacters(in: .whitespaces) + ($0.kind == .cue ? "!" : "") }.filter { !$0.isEmpty }
        #expect(found == ["One", "[a]!", "[b c]!", "two", "th", "[d]!", "ree", "[e]!"])
    }

    /// Plain words break as in one piece. With emoji and Chinese, Core Text judges a long text a little differently, so there each line only has to fit.
    @Test(arguments: [(true, ["one", "[pause]", "extraordinarily", "a", "naïve  ", "well-known,"]), (false, ["one", "京都の桜はとても", "👩‍👩‍👧", "שלום", String(repeating: "x", count: 90)])])
    func aLongParagraphBreaksInPieces(isPlain: Bool, words: [String]) {
        let text = (0..<900).map { words[($0 * 7 + $0 / 11) % words.count] }.joined(separator: " ") as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: ScriptLayout.font(size: 24)]
        func lines(_ pieceLength: Int) -> [NSRange] {
            var breaker = LineBreaker(text: text, attributes: attributes, width: 300, pieceLength: pieceLength), found: [NSRange] = [], start = 0
            while start < text.length {
                found.append(breaker.line(from: start))
                start = NSMaxRange(found[found.count - 1])
            }
            return found
        }
        func width(_ line: NSRange) -> Double {
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.substring(with: line), attributes: attributes))
            return CTLineGetTypographicBounds(line, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(line)
        }
        let whole = lines(1_000_000), pieces = [16, 300, 2000].map(lines)
        #expect(whole.count > 150 && pieces.allSatisfy { isPlain ? $0 == whole : $0.count <= whole.count && $0.allSatisfy { width($0) <= 300 } })
    }

    @Test func cuesAreShownButNotRead() {
        let text = "Hello [pause] there. [look at Ana]\n\"Quoted\" words, and a [half open"
        #expect(ScriptText.words(in: text).map { $0.trimmingCharacters(in: .alphanumerics.inverted) } == ["Hello", "there", "Quoted", "words", "and", "a", "half", "open"])
        let layout = ScriptLayout.make(text, width: 160, fontSize: 28)
        #expect(layout.words == 8)
        #expect(layout.lines.flatMap(\.pieces).contains { $0.kind == .cue && $0.text.contains("pause") })
        #expect(layout.lines.allSatisfy { $0.pieces.map(\.text).joined().trimmingCharacters(in: .whitespaces) == $0.text })
        #expect(layout.lines.last.map { $0.firstWord + $0.words } == 8)
        #expect(ScriptLayout.make("[pause]", width: 200, fontSize: 28).words == 0)
    }

    @Test func piecesCoverLongWordsOnce() {
        let layout = ScriptLayout.make(String(repeating: "Donaudampfschiff", count: 6) + " endet hier", width: 200, fontSize: 28)
        #expect(layout.words == 3)
        #expect(layout.lines.flatMap(\.pieces).filter { $0.kind == .word }.count == 3)
        #expect(layout.readingPosition(ofWord: 0) == 0.5)
    }

    @Test func languageComesFromTheScript() {
        let american = Locale(identifier: "en-US"), british = Locale(identifier: "en-GB")
        #expect(ScriptText.locale(of: "Good morning everyone, and thank you for being here today.", current: british) == british)
        #expect(ScriptText.locale(of: "Buenos días a todos y muchas gracias por estar aquí esta mañana.", current: american).identifier == "es-ES")
        #expect(ScriptText.locale(of: "", current: british) == british)
    }

    // MARK: Library

    @MainActor @Test func oldScriptIsCarriedOver() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = folder.appending(path: "script.txt"), text = "  Hello 👋\r\n\n[pause] ünd more.  \n"
        try Data(text.utf8).write(to: old)
        let first = model(folder)
        #expect(first.text == text)
        first.add(PrompterScript(title: "Second", text: "Another one"))
        first.stop()
        #expect(try Data(contentsOf: old) == Data(text.utf8))
        let again = model(folder)
        #expect(again.archive.library.scripts.map(\.text) == [text, "Another one"])
        #expect(again.script.name == "Second")
        again.stop()
    }

    @MainActor @Test func damagedLibraryIsNeverOverwritten() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "scripts.json")
        try Data("{oops".utf8).write(to: file)
        let model = model(folder)
        #expect(model.archive.loadFailure != nil)
        model.add(PrompterScript(text: "New"))
        model.stop()
        #expect(try Data(contentsOf: file) == Data("{oops".utf8))
    }

    @MainActor @Test func switchingDeletingAndPuttingBack() {
        let model = model(temporaryFolder())
        model.paste("First script here")
        model.paste("  \n")
        #expect(model.importFailure != nil)
        model.paste("Second script here")
        #expect(model.archive.library.scripts.count == 2 && model.importFailure == nil)
        let second = model.script.id
        model.select(model.archive.library.scripts[0].id)
        #expect(model.text == "First script here" && model.playback.position == 0)
        model.select(second)
        model.setLength(90)
        model.removeScript()
        #expect(model.text == "First script here")
        model.putBack()
        #expect(model.script.id == second && model.script.length == 90 && model.removed == nil)
        model.removeScript()
        model.removeScript()
        #expect(!model.hasText && model.archive.library.scripts.count == 1)
        model.putBack()
        #expect(model.archive.library.scripts.map(\.text) == ["First script here"])
        model.putBack()
        #expect(model.archive.library.scripts.map(\.text) == ["First script here", "Second script here"] && model.removed == nil)
        model.stop()
    }

    @Test func namesComeFromTheText() {
        #expect(PrompterScript(title: " Pitch ").name == "Pitch")
        #expect(PrompterScript(text: "\n[pause]\n Hello all").name == "Hello all")
        #expect(PrompterScript(text: "Thanks for joining the annual meeting of everyone").name == "Thanks for joining the annual…")
        #expect(PrompterScript().name == "Untitled")
    }

    // MARK: Import

    @Test func markdownLosesItsMarks() {
        let text = "---\ntitle: x\n---\n# Big **news**\n\n- one [link](https://a.b)\n- [x] done\n> quoted `code`\n\n***\n1. first [pause]\n```\nraw\n```"
        #expect(ScriptImport.markdown(text) == "# Big news\n\none link\ndone\nquoted code\n\n1. first [pause]\nraw")
    }

    @Test func readsTextAndRTF() throws {
        #expect(try ScriptImport.text(from: Data([0xEF, 0xBB, 0xBF]) + Data("Hi\r\nyou".utf8), type: "txt") == "Hi\nyou")
        #expect(try ScriptImport.text(from: "Grüße".data(using: .utf16)!, type: "txt") == "Grüße")
        #expect(try ScriptImport.text(from: "Café".data(using: .windowsCP1252)!, type: "txt") == "Café")
        let rtf = try NSAttributedString(string: "Rich text").data(from: NSRange(location: 0, length: 9), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        #expect(try ScriptImport.text(from: rtf, type: "rtf") == "Rich text")
        #expect(throws: ScriptImport.Failure.notText) { try ScriptImport.text(from: Data([0, 1, 2, 0xFF]), type: "txt") }
    }

    @MainActor @Test func importsFilesWithTheirNames() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = folder.appending(path: "Keynote.md"), empty = folder.appending(path: "Empty.txt")
        try Data("# Hello\nAll".utf8).write(to: good)
        try Data(" ".utf8).write(to: empty)
        let model = model(folder.appending(path: "store"))
        await model.open(files: [good])
        #expect(model.script.name == "Keynote" && model.text == "# Hello\nAll")
        await model.open(files: [empty])
        #expect(model.importFailure == "That file is empty." && model.archive.library.scripts.count == 1)
        model.stop()
    }

    // MARK: Pace

    @Test(arguments: [("2:30", 150), ("1:04:00", 3840), ("90s", 90), ("3", 180), ("1.5", 90), ("1,5 min", 90), ("2m", 120)])
    func readsLengths(_ text: String, _ seconds: Int) { #expect(Pace.parse(text) == seconds) }

    @Test(arguments: ["", "abc", "2:75", "0", "-3", "9999", "1:2:3:4", ":30", "nan"]) func rejectsOtherLengths(_ text: String) { #expect(Pace.parse(text) == nil) }

    @MainActor @Test func targetLengthSetsTheSpeed() {
        let model = model(temporaryFolder())
        model.text = Array(repeating: "word", count: 400).joined(separator: " ")
        model.setLength(200)
        #expect(model.speed == 120 && !model.isTooFast)
        #expect(abs(model.timeLeft(at: Date()) - 200) < 0.001)
        model.changeSpeed(by: 10)
        #expect(model.speed == 120)
        model.setLength(60)
        #expect(model.isTooFast)
        #expect(Pace.surplus(words: 400, seconds: 60) == 210)
        model.setLength(nil)
        #expect(model.speed == 130)
        model.stop()
    }

    // MARK: Rewriting

    private final class FakeWriter: ScriptWriter, @unchecked Sendable {
        var isAvailable = true
        var failure: Error?
        private(set) var instructions: [String] = []

        func rewrite(_ text: String, following instructions: String) async throws -> String {
            await MainActor.run { self.instructions.append(instructions) }
            if let failure { throw failure }
            return text.uppercased()
        }
    }

    @MainActor @Test func rewriteWaitsForADecision() async throws {
        let model = model(temporaryFolder()), state = NotchState()
        model.text = "Hello there"
        model.isEditing = true
        model.startRewrite(.easier, holding: state)
        #expect(state.holds == 1)
        try await eventually("The result arrives") { model.rewrite.phase == .ready("HELLO THERE") }
        #expect(model.text == "Hello there")
        model.discardRewrite()
        #expect(model.text == "Hello there" && model.isEditing && state.holds == 0)
        model.startRewrite(.shorter, holding: state)
        try await eventually("The result arrives") { model.rewrite.phase == .ready("HELLO THERE") }
        model.useRewrite()
        #expect(model.text == "HELLO THERE" && state.holds == 0)
        model.undoRewrite()
        #expect(model.text == "Hello there" && model.replaced == nil)
        model.stop()
    }

    @MainActor @Test func failedRewriteLeavesTheScript() async throws {
        let writer = FakeWriter()
        writer.failure = ScriptStore.Failure.notText
        let model = model(temporaryFolder(), writer: writer)
        model.text = "Hello there"
        model.startRewrite(.easier, holding: NotchState())
        try await eventually("It says so") { if case .failed = model.rewrite.phase { true } else { false } }
        model.useRewrite()
        #expect(model.text == "Hello there")
        writer.isAvailable = false
        #expect(!model.canRewrite)
        model.stop()
    }

    @Test func longScriptsAreSplitWithoutLosingWords() {
        let sentence = "This is one plain sentence with nine words here. "
        let text = String(repeating: sentence, count: 120) + "\nShort end."
        let job = RewriteJob(kind: .fit, text: text, words: 541)
        #expect(job.parts.count > 1 && job.parts.allSatisfy { $0.count <= RewriteJob.partLimit })
        #expect(job.parts.flatMap(ScriptText.words).count == ScriptText.words(in: text).count)
        #expect(RewriteJob(kind: .fit, text: "one two three four five six seven eight nine ten", words: 20).instructions(for: "one two three four five").contains("about 10 words"))
    }

    // MARK: Options

    @MainActor @Test func oldTextSizeMovesIntoTheOptions() {
        let defaults = MemoryDefaults()
        defaults.set("large", forKey: PrompterModel.sizeKey)
        let preferences = Preferences(defaults: nil), model = model(temporaryFolder(), preferences: preferences, defaults: defaults)
        #expect(preferences.values.prompterOptions.textSize == .large)
        #expect(defaults.string(forKey: PrompterModel.sizeKey) == nil)
        model.stop()
    }

    @Test func oldSavedOptionsStillLoad() throws {
        #expect(Preferences.decode(Data(#"{"prompterSpeed":150,"prompterOptions":{}}"#.utf8)).prompterOptions == PrompterOptions())
        let some = Preferences.decode(Data(#"{"prompterSpeed":150,"prompterOptions":{"isMirrored":true,"countdown":5}}"#.utf8))
        #expect(some.prompterOptions.isMirrored && some.prompterOptions.countdown == 5 && some.prompterOptions.hidesFromScreenSharing && some.prompterSpeed == 150)
        var changed = PreferenceValues()
        changed.prompterOptions = PrompterOptions(followsVoice: true, textSize: .small, columnWidth: .wide, lineSpacing: .open, highlight: .line,
                                                  isMirrored: true, countdown: 0, pausesOnHover: false, hidesFromScreenSharing: false)
        #expect(Preferences.decode(Preferences.encode(changed)) == changed)
    }

    @Test func highlightKeepsEveryWord() {
        let line = ScriptLayout.make("Say [slowly] these words", width: 900, fontSize: 28).lines[0]
        #expect(String(ScriptReader.styled(line, word: 1).characters) == "Say [slowly] these words")
        let colors = ScriptReader.styled(line, word: 1).runs.count
        #expect(colors > ScriptReader.styled(line, word: nil).runs.count)
    }
}
