import AppKit
import AVFoundation
import PDFKit
import Testing
@testable import JPYKit

/// One after another, because each starts an encoder and other tests measure time.
@MainActor @Suite(.serialized) final class ShelfSmallerTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-small-\(UUID().uuidString)")
    private var made: URL { folder.appending(path: "Pictures/jpy") }
    private var work: URL { folder.appending(path: "work") }
    /// The program these tests were built with. It ends right after the file, long before it would open anything.
    private let helper = Bundle(for: ShelfSmallerTests.self).bundleURL.deletingLastPathComponent().appending(path: "jpy")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    private func queue(helper: URL? = nil, made: URL? = nil, work: URL? = nil, patience: Duration = .seconds(600)) -> ShelfSmallerQueue {
        ShelfSmallerQueue(made: made ?? self.made, work: work ?? self.work, helper: helper ?? self.helper, patience: patience)
    }

    private func shelf(_ queue: ShelfSmallerQueue, _ files: [URL] = []) -> ShelfModel {
        let model = ShelfModel(store: ShelfStore(folder: folder.appending(path: "store")), inbox: NotificationCenter(), made: made, smaller: queue)
        model.add(files: files)
        return model
    }

    private func names(in folder: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    /// Everything that was asked for, once it is over.
    private func outcome(of queue: ShelfSmallerQueue, _ files: [URL], for purpose: ShelfSmaller.Purpose = .message) async throws -> ShelfSmallerQueue.Outcome {
        var ended: ShelfSmallerQueue.Outcome?
        queue.onEnd = { ended = $0 }
        queue.add(files, for: purpose)
        try await eventually("ends") { ended != nil }
        return try #require(ended)
    }

    // MARK: Files to try it with

    /// Noise, which no encoder makes small by itself, filmed upright at a known place.
    private func film(_ name: String = "Film.mov") async throws -> URL {
        let url = folder.appending(path: name), writer = try AVAssetWriter(outputURL: url, fileType: .mov), place = AVMutableMetadataItem()
        (place.identifier, place.value) = (.quickTimeMetadataLocationISO6709, "+12.9716+077.5946/" as NSString)
        place.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
        writer.metadata = [place]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 16_000_000]])
        input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<60 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            arc4random_buf(CVPixelBufferGetBaseAddress(pixels)!, CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    /// Silence takes no room on the disk, however long it is. An hour of it keeps an encoder busy for a while.
    private func sound(_ name: String, seconds: Int, isNoise: Bool = false) throws -> URL {
        let url = folder.appending(path: name), bytes = seconds * 176_400
        func little(_ value: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(value >> ($0 * 8) & 255) }) }
        var head = Data("RIFF".utf8) + little(36 + bytes, 4) + Data("WAVEfmt ".utf8)
        head += little(16, 4) + little(1, 2) + little(2, 2) + little(44_100, 4)
        head += little(176_400, 4) + little(4, 2) + little(16, 2) + Data("data".utf8) + little(bytes, 4)
        try head.write(to: url)
        let file = try FileHandle(forWritingTo: url)
        if isNoise {
            var noise = Data(count: bytes)
            noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
            try file.write(contentsOf: head + noise)
        } else { try file.truncate(atOffset: UInt64(head.count + bytes)) }
        try file.close()
        return url
    }

    /// Two pages with words and links, and a picture of `side` pixels on the first.
    private func document(_ name: String = "Report.pdf", side: Int = 1600, words: String = "Words that stay") throws -> URL {
        let url = folder.appending(path: name)
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
        for page in 1...2 {
            context.beginPDFPage(nil)
            if page == 1, side > 0 {
                var noise = Data(count: side * side * 4)
                noise.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
                let provider = try #require(CGDataProvider(data: noise as CFData)), space = CGColorSpaceCreateDeviceRGB()
                let picture = try #require(CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                                                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
                context.draw(picture, in: CGRect(x: 100, y: 100, width: 400, height: 400))
            }
            context.textPosition = CGPoint(x: 50, y: 780)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "\(words) \(page)", attributes: [.font: NSFont.systemFont(ofSize: 18)])), context)
            context.setURL(URL(string: "https://example.com/\(page)")! as CFURL, for: CGRect(x: 50, y: 770, width: 200, height: 30))
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }

    /// Written by hand, for what no tool here makes.
    private func rawDocument(_ name: String, catalog: String = "", picture: (head: String, data: Data)? = nil) throws -> URL {
        let draw = "q 500 0 0 500 50 50 cm /I Do Q"
        var objects = [Data("<</Type/Catalog/Pages 2 0 R\(catalog)>>".utf8), Data("<</Type/Pages/Kids[3 0 R]/Count 1>>".utf8),
                       Data("<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Resources<</XObject<</I 5 0 R>>>>/Contents 4 0 R>>".utf8),
                       Data("<</Length \(draw.utf8.count)>>\nstream\n\(draw)\nendstream".utf8)]
        let data = picture?.data ?? Data(count: 1)
        objects.append(Data("<</Type/XObject/Subtype/Image\(picture?.head ?? "/Width 1/Height 1/BitsPerComponent 8/ColorSpace/DeviceGray")/Length \(data.count)>>\nstream\n".utf8) + data + Data("\nendstream".utf8))
        var file = Data("%PDF-1.7\n".utf8), places: [Int] = []
        for (index, object) in objects.enumerated() {
            places.append(file.count)
            file += Data("\(index + 1) 0 obj\n".utf8) + object + Data("\nendobj\n".utf8)
        }
        let table = file.count, rows = places.map { String(format: "%010d 00000 n \n", $0) }.joined()
        file += Data("xref\n0 \(objects.count + 1)\n0000000000 65535 f \n\(rows)trailer\n<</Size \(objects.count + 1)/Root 1 0 R>>\nstartxref\n\(table)\n%%EOF".utf8)
        let url = folder.appending(path: name)
        try file.write(to: url)
        return url
    }

    /// Stands in for the second jpy.
    private func program(_ commands: String) throws -> URL {
        let url = folder.appending(path: "stand-in-\(UUID().uuidString)")
        try Data("#!/bin/sh\n\(commands)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    // MARK: What comes out

    @Test func aVideoBecomesASmallerOneBesideIt() async throws {
        let source = try await film(), before = try Data(contentsOf: source), queue = queue(), model = shelf(queue, [source])
        model.setVisible(true)
        model.makeSmaller([source], for: .message)
        #expect(queue.jobs.first?.isRunning == false && model.compact?.isLive == true)
        try await eventually("a second card") { model.items.count == 2 }
        #expect(model.items.map(\.name) == ["Film small.mp4", "Film.mov"])
        let small = try #require(model.items.first?.file?.url), asset = AVURLAsset(url: small), size = try #require(ShelfSmaller.size(of: small))
        #expect(small.deletingLastPathComponent().path == made.path && names(in: made) == ["Film small.mp4"] && names(in: work).isEmpty)
        #expect(Double(size) < Double(before.count) / 2)
        #expect(try Data(contentsOf: source) == before, "The original is only read")
        try await eventually("says so") { model.outcome?.text == "\(ShelfSmallerQueue.Outcome.size(Int64(before.count))), now \(ShelfSmallerQueue.Outcome.size(size))" }
        #expect(model.compact?.symbol == "checkmark.circle.fill" && model.compact?.progress == nil)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first), (natural, turn) = try await track.load(.naturalSize, .preferredTransform)
        let shown = natural.applying(turn)
        #expect(abs(shown.height) > abs(shown.width), "Still upright")
        #expect(try await abs(asset.load(.duration).seconds - 2) < 0.2)
        #expect(try await AVMetadataItem.metadataItems(from: asset.load(.metadata), filteredByIdentifier: .quickTimeMetadataLocationISO6709).isEmpty, "Not where it was filmed")
        // Again, and to keep, and nothing is written over.
        #expect(try await outcome(of: queue, [source], for: .keep).made == ["Film small 2.mp4"])
        #expect(names(in: made) == ["Film small 2.mp4", "Film small.mp4"])
        try await eventually("the tick leaves") { model.compact == nil }
        model.stop()
    }

    @Test(arguments: ShelfSmaller.Purpose.allCases) func aSoundKeepsItsLength(purpose: ShelfSmaller.Purpose) async throws {
        let source = try sound("Voice.wav", seconds: 20), ended = try await outcome(of: queue(), [source], for: purpose)
        #expect(ended.left.isEmpty && ended.after * 5 < ended.before && names(in: made) == ["Voice small.m4a"])
        let asset = AVURLAsset(url: made.appending(path: "Voice small.m4a"))
        #expect(try await abs(asset.load(.duration).seconds - 20) < 0.2)
    }

    @Test(arguments: ShelfSmaller.Purpose.allCases) func aDocumentKeepsItsWordsLinksAndPages(purpose: ShelfSmaller.Purpose) async throws {
        let source = try document(), ended = try await outcome(of: queue(), [source], for: purpose)
        #expect(ended.left.isEmpty && ended.after * 2 < ended.before)
        let old = try #require(PDFDocument(url: source)), new = try #require(PDFDocument(url: made.appending(path: "Report small.pdf")))
        #expect(new.pageCount == 2 && new.string == old.string && new.string?.contains("Words that stay 2") == true)
        #expect((0..<2).map { new.page(at: $0)?.annotations.first?.url?.absoluteString } == ["https://example.com/1", "https://example.com/2"])
        var resources: CGPDFDictionaryRef?, pictures: CGPDFDictionaryRef?, width = 0
        let page = try #require(new.page(at: 0)?.pageRef?.dictionary)
        CGPDFDictionaryGetDictionary(page, "Resources", &resources)
        CGPDFDictionaryGetDictionary(try #require(resources), "XObject", &pictures)
        CGPDFDictionaryApplyBlock(try #require(pictures), { _, object, _ in
            var stream: CGPDFStreamRef?
            if CGPDFObjectGetValue(object, .stream, &stream), let stream, let head = CGPDFStreamGetDictionary(stream) { CGPDFDictionaryGetInteger(head, "Width", &width) }
            return true
        }, nil)
        #expect(purpose == .keep ? width == 1600 : (790...810).contains(width), "Two pixels for each point, or all of them")
    }

    // MARK: What stays as it is

    @Test func whatCannotGetSmallerLeavesNothingBehind() async throws {
        let locked = folder.appending(path: "Locked.pdf"), junk = Data(String(repeating: "Not what its name says. ", count: 200).utf8)
        #expect(PDFDocument(url: try document("Open.pdf", side: 200))?.write(to: locked, withOptions: [.userPasswordOption: "a", .ownerPasswordOption: "b"]) == true)
        for name in ["Junk.pdf", "Junk.mov", "Junk.mp3"] { try junk.write(to: folder.appending(path: name)) }
        try Data().write(to: folder.appending(path: "Empty.mp4"))
        let whole = try Data(contentsOf: try await film())
        try whole.prefix(whole.count / 2).write(to: folder.appending(path: "Half.mov"))
        // Four hundred million pixels, all white, in three kilobytes.
        let trap = try rawDocument("Trap.pdf", picture: ("/Width 20000/Height 20000/BitsPerComponent 1/ColorSpace/DeviceGray/Filter/CCITTFaxDecode/DecodeParms<</K -1/Columns 20000/Rows 20000>>", Data(repeating: 255, count: 2501)))
        let expected: [(URL, ShelfSmaller.Trouble)] = [
            (locked, .protected), (try document("Words.pdf", side: 0), .notSmaller), (trap, .notSmaller),
            (try rawDocument("Signed.pdf", catalog: "/AcroForm<</SigFlags 3/Fields[]>>"), .wouldLose),
            (try rawDocument("Attached.pdf", catalog: "/Names<</EmbeddedFiles<</Names[]>>>>"), .wouldLose),
            (try rawDocument("Hidden.pdf", catalog: "/OCProperties<</OCGs[5 0 R]/D<</OFF[5 0 R]>>>>"), .wouldLose),
            (folder.appending(path: "Junk.pdf"), .unreadable), (folder.appending(path: "Junk.mov"), .unreadable), (folder.appending(path: "Junk.mp3"), .unreadable),
            (folder.appending(path: "Empty.mp4"), .unreadable), (folder.appending(path: "Half.mov"), .unreadable), (folder.appending(path: "Never.mov"), .gone),
        ]
        let ended = try await outcome(of: queue(), expected.map(\.0))
        #expect(ended.made.isEmpty)
        for (left, (file, trouble)) in zip(ended.left, expected) { #expect(left.name == file.lastPathComponent && left.trouble == trouble, "\(left)") }
        #expect(names(in: made).isEmpty && names(in: work).isEmpty)
        #expect(ended.text == "12 of 12 left as they are" && ended.isProblem)
    }

    /// macOS turns some letters into others that only look the same, and then nobody finds the word again.
    @Test func aDocumentThatWouldLoseItsLettersStaysAsItIs() async throws {
        let source = try document("Thai.pdf", words: "ข้อตกลงสิทธิ์การใช้งาน"), ended = try await outcome(of: queue(), [source])
        let result = PDFDocument(url: made.appending(path: "Thai small.pdf"))
        func letters(_ document: PDFDocument?) -> String? { document?.string.map { $0.filter { !$0.isWhitespace } } }
        // A later macOS may do better.
        #expect(result == nil ? ended.left.map(\.trouble) == [.wouldLose] : letters(result) == letters(PDFDocument(url: source)))
    }

    @Test func oneThatFailsDoesNotHoldUpTheNext() async throws {
        let queue = queue(), model = shelf(queue), voice = try sound("Voice.wav", seconds: 5)
        let ended = try await outcome(of: queue, [folder.appending(path: "Gone.mov"), voice, voice])
        #expect(ended.made.count == 1 && ended.text == "1 of 2 left as it is" && ended.details == "Gone.mov: The file is gone", "The same one twice is one")
        #expect(model.items.map(\.name) == ["Voice small.m4a"])
    }

    // MARK: Stopping

    @Test func stoppingEndsItAndTheNextOneGoesOn() async throws {
        let queue = queue(), long = try sound("Long.wav", seconds: 36_00 * 3), short = try sound("Short.wav", seconds: 5)
        var ended: ShelfSmallerQueue.Outcome?
        queue.onEnd = { ended = $0 }
        queue.add([long, short], for: .message)
        try await eventually("moves") { (queue.jobs.first?.percent ?? 0) > 0 }
        #expect(queue.jobs.map(\.amount).last == "Waiting" && queue.compact?.progress != nil)
        queue.cancel(try #require(queue.jobs.first).id)
        #expect(queue.jobs.map(\.name) == ["Short.wav"])
        try await eventually("ends") { ended != nil }
        #expect(ended?.made.count == 1 && ended?.left == [] && names(in: made) == ["Short small.m4a"] && names(in: work).isEmpty)
        // Everything at once, as when the shelf is taken out of jpy.
        ended = nil
        queue.add([long, short], for: .message)
        try await eventually("runs") { (queue.jobs.first?.percent ?? 0) > 0 }
        queue.stop()
        #expect(!queue.isWorking && queue.compact == nil)
        try await eventually("cleans up") { names(in: work).isEmpty }
        #expect(ended == nil && names(in: made) == ["Short small.m4a"])
    }

    /// Whatever ends jpy also closes the pipe. Nothing is left to tidy up at the next start.
    @Test func theSecondJpyLeavesWithTheFirst() async throws {
        let place = ShelfSmallerProcess.folder(in: work), process = Process(), input = Pipe(), output = Pipe()
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        process.executableURL = helper
        process.arguments = ["--make-smaller", "message", try sound("Long.wav", seconds: 36_00 * 3).path, place.path]
        (process.standardInput, process.standardOutput) = (input, output)
        try process.run()
        _ = await Task.detached { output.fileHandleForReading.availableData }.value
        #expect(process.isRunning && names(in: place) == ["out.m4a"])
        try input.fileHandleForWriting.close()
        try await eventually("is gone") { !process.isRunning }
        #expect(names(in: work).isEmpty && process.terminationStatus != 0)
    }

    /// It deletes the folder it is given, so it takes only one of ours.
    @Test func theSecondJpyRefusesOtherFolders() async throws {
        let mine = folder.appending(path: "Mine"), process = Process()
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        process.executableURL = helper
        process.arguments = ["--make-smaller", "message", try sound("Voice.wav", seconds: 5).path, mine.path]
        process.standardInput = FileHandle.nullDevice
        try process.run()
        try await eventually("ends") { !process.isRunning }
        #expect(process.terminationStatus == ShelfSmaller.Trouble.failed.rawValue && FileManager.default.fileExists(atPath: mine.path))
    }

    @Test func aStuckOrCrashedOneIsOver() async throws {
        let source = try sound("Voice.wav", seconds: 5)
        let stuck = try await outcome(of: queue(helper: program("printf '\\052'; touch \"$4/out.m4a\"; exec sleep 600"), patience: .milliseconds(300)), [source])
        let crashed = try await outcome(of: queue(helper: program("touch \"$4/out.m4a\"; kill -SEGV $$")), [source])
        let absent = try await outcome(of: queue(helper: folder.appending(path: "not there")), [source])
        for ended in [stuck, crashed, absent] { #expect(ended.left.map(\.trouble) == [.failed] && ended.text == "Could not make it smaller") }
        #expect(names(in: work).isEmpty && names(in: made).isEmpty)
    }

    @Test func aFullDiskCostsNothing() async throws {
        let disk = try TinyDisk(), target = disk.folder.appending(path: "jpy"), source = try sound("Voice.wav", seconds: 10, isNoise: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try disk.fill()
        try disk.makeRoom(bytes: 40_000)
        let elsewhere = try await outcome(of: queue(made: target), [source])
        #expect(elsewhere.left.map(\.trouble) == [.diskFull], "80 KB for 40")
        #expect(names(in: target).isEmpty)
        let whileWorking = try await outcome(of: queue(work: target), [source])
        #expect(whileWorking.left.map(\.trouble) == [.diskFull])
        #expect(names(in: target).isEmpty && names(in: made).isEmpty)
    }

    /// Quit while a film was being copied to another disk. Nobody would ever find the hidden rest.
    @Test func aRestFromTheLastTimeGoesAtTheStart() async throws {
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        for name in [".jpy-smaller-1", ".mine", "Film small.mp4"] { try Data(count: 9).write(to: made.appending(path: name)) }
        await queue().tidy()
        #expect(names(in: made) == [".mine", "Film small.mp4"])
    }

    /// A shut pipe asks it to tidy up, also when jpy erases everything and is gone before it can do so itself.
    @Test func whatIsStoppedTidiesUpByItself() async throws {
        let queue = queue(helper: try program("touch \"$4/out.m4a\" '\(folder.path)/began'; cat > /dev/null; touch '\(folder.path)/tidied'"))
        queue.add([try sound("Voice.wav", seconds: 1)], for: .message)
        try await eventually("began") { names(in: folder).contains("began") }
        queue.stop()
        try await eventually("cleans up") { names(in: work).isEmpty }
        #expect(names(in: folder).contains("tidied"))
    }

    // MARK: On the shelf

    /// The size of a link is the length of the path in it.
    @Test func aLinkIsAsLargeAsItsFile() async throws {
        let link = folder.appending(path: "Link.wav")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: try sound("Voice.wav", seconds: 20))
        let ended = try await outcome(of: queue(), [link])
        #expect(ended.left.isEmpty && ended.after * 5 < ended.before && names(in: made) == ["Link small.m4a"])
    }

    /// A video from Photos exists only on the shelf. Nobody needs its card any more once a smaller one is on its way.
    @Test func aReceivedFileStaysUntilTheSmallerOneIsThere() async throws {
        let queue = queue(), model = shelf(queue), store = folder.appending(path: "store")
        model.setVisible(true)
        model.receive(try Data(contentsOf: try sound("Voice.wav", seconds: 20)), named: "Voice.wav")
        let first = try sound("First.wav", seconds: 20), received = try #require(model.items.first?.file?.url)
        var ended: ShelfSmallerQueue.Outcome?
        let onEnd = queue.onEnd
        queue.onEnd = { ended = $0; onEnd($0) }
        model.makeSmaller([first, received], for: .message)
        model.clear()
        model.setVisible(false)
        try await eventually("ends") { ended != nil }
        #expect(ended?.left == [] && names(in: made) == ["First small.m4a", "Voice small.m4a"])
        let left = FileManager.default.enumerator(atPath: store.path)?.compactMap { $0 as? String } ?? []
        #expect(!left.contains { $0.hasSuffix("Voice.wav") }, "Then it goes, as it would have")
    }

    @Test func anotherSetupLetsItFinish() async throws {
        let preferences = Preferences(defaults: nil), queue = queue()
        (preferences.values.pages, preferences.values.pinned, preferences.values.compactOrder, preferences.values.clipboardShortcut) = ([], [.shelf], [], nil)
        preferences.values.shelfOptions.showsDownloads = false
        let model = shelf(queue), services = Services(preferences: preferences, shelf: model)
        services.syncRunning()
        model.makeSmaller([try sound("Voice.wav", seconds: 5)], for: .message)
        preferences.values.pinned = []
        services.syncRunning()
        try await eventually("is over") { !queue.isWorking }
        #expect(names(in: made) == ["Voice small.m4a"])
        try await eventually("goes") { !services.isVisiting(.shelf) }
    }

    @Test func onlyWhatCanGetSmallerIsOffered() throws {
        let text = folder.appending(path: "Text.txt")
        try Data("a".utf8).write(to: text)
        let model = shelf(queue(), [try document(side: 0), try sound("Voice.wav", seconds: 1), text])
        func choices() -> [String]? { model.actions.menu(for: model.items[0].id, in: NSView()).item(withTitle: "Make smaller")?.submenu?.items.map(\.title) }
        model.selectAll()
        #expect(choices() == ["For a message", "To keep"])
        model.select(model.items[2].id)
        #expect(model.actions.menu(for: model.items[2].id, in: NSView()).item(withTitle: "Make smaller") == nil)
    }

    @Test func itGoesBeforeADownloadAndWaitsToBeSeen() async throws {
        let queue = queue(), model = shelf(queue)
        model.downloads.loadDemo([ShelfDemo.downloads[0]])
        #expect(model.compact?.text == "42%")
        queue.loadDemo([.init(source: folder.appending(path: "Film.mov"), purpose: .message, isRunning: true, percent: 7)])
        #expect(model.compact?.text == "7%" && model.compact?.spokenText == "Making Film.mov smaller, 7%")
        queue.loadDemo()
        #expect(model.compact?.text == "42%")
        model.makeSmaller([folder.appending(path: "Gone.mov")], for: .message)
        try await eventually("is over") { model.outcome?.text == "The file is gone" }
        #expect(model.compact?.text == "Not done")
        try await eventually("the closed notch is done with it") { queue.justDone == nil }
        #expect(model.compact?.text == "42%" && model.outcome != nil, "The shelf was closed")
        model.setVisible(true)
        #expect(model.outcome != nil)
        model.setVisible(false)
        #expect(model.outcome == nil)
    }

    @Test func aClosedWindowLetsItFinish() async throws {
        let queue = queue(), model = shelf(queue), services = Services(preferences: Preferences(defaults: nil), shelf: model)
        services.preferences.values.pages = [Page(left: .timer)]
        services.visit(.shelf)
        model.makeSmaller([try sound("Voice.wav", seconds: 5)], for: .message)
        services.leave(.shelf)
        #expect(services.isVisiting(.shelf) && queue.isWorking)
        try await eventually("finishes and goes") { !services.isVisiting(.shelf) }
        #expect(names(in: made) == ["Voice small.m4a"])
    }
}
