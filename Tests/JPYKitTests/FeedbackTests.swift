import AppKit
import AVFoundation
import Testing
import UniformTypeIdentifiers
@testable import JPYKit

@MainActor @Suite(.serialized) struct FeedbackTests {
    private let folder = URL.temporaryDirectory.appending(path: "jpy-feedback-\(UUID().uuidString)")
    private let board = NSPasteboard.withUniqueName()

    private func model(opens: Bool = true, opened: @escaping (URL) -> Void = { _ in }) -> FeedbackModel {
        var world = FeedbackModel.World()
        world.open = { opened($0); return opens }
        world.pasteboard = { [board] in board }
        return FeedbackModel(store: FeedbackStore(folder: folder), world: world)
    }

    private func fields(_ url: URL) -> [String: String] {
        let items = URLComponents(string: url.absoluteString.replacing("+", with: "%20"))?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    private func picture(_ size: Int = 40) -> CGImage {
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(.init(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size / 2))
        return context.makeImage()!
    }

    // MARK: The address

    @Test func fillsTheFormOnGitHub() {
        let issue = FeedbackIssue(kind: .bug, text: "  Timer & clock stop at 50%\nEvery + time #2 ", details: ["jpy 0.1.0", "Look: Mono"])
        #expect(issue.url.absoluteString.hasPrefix("https://github.com/DevSingularity/jpy/issues/new?template=bug.yml&"))
        #expect(!issue.isShortened)
        let encoded = issue.url.absoluteString
        #expect(encoded.contains("title=Timer+%26+clock+stop+at+50%25&") && encoded.contains("%0AEvery+%2B+time+%232"))
        #expect(encoded.hasSuffix("details=jpy+0.1.0%0ALook%3A+Mono"))
    }

    @Test(arguments: ["word ", "नमस्ते ", "👩‍👩‍👧 ", "%&\n"])
    func aLongTextStaysUnderTheLimit(piece: String) {
        let issue = FeedbackIssue(kind: .bug, text: "Start " + String(repeating: piece, count: 9000), details: FeedbackDetails.sample.lines)
        let whole = "https://github.com/login?return_to=" + issue.url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics)!
        #expect(issue.isShortened && issue.url.absoluteString.count < FeedbackIssue.limit)
        // Letters, dots and dashes stay as they are in both, so this counts a little more than jpy does.
        #expect(whole.count < FeedbackIssue.limit + 200 && whole.count > FeedbackIssue.limit * 2 / 3)
        #expect(fields(issue.url)["text"]?.hasSuffix(FeedbackIssue.more) == true && fields(issue.url)["details"]?.contains("Mac15,3") == true)
    }

    @Test func everyFormHasTheFieldsJpyFills() throws {
        let forms = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../.github/ISSUE_TEMPLATE")
        for kind in FeedbackKind.allCases {
            let form = try String(contentsOf: forms.appending(path: kind.form), encoding: .utf8)
            #expect(form.contains("id: text") && form.contains("id: media") && form.contains("label: Pictures and videos"))
            #expect(form.contains("id: details") == (kind == .bug))
        }
    }

    @Test func detailsNameOnlyWhatIsListed() {
        var values = PreferenceValues()
        values.weatherOptions.placeNames = ["home": "Secret Street"]
        let lines = FeedbackDetails.current(values).lines
        #expect(lines.map { $0.prefix { $0 != ":" && $0 != " " } } == ["jpy", "macOS", "Mac", "Displays", "Look", "Components"])
        for secret in [NSUserName(), NSFullUserName(), Host.current().localizedName ?? "-", "/Users", "Secret Street"] where secret.count > 3 { #expect(!lines.joined().contains(secret)) }
    }

    // MARK: The draft

    @Test func whatIsWrittenSurvivesUntilItIsSent() async throws {
        var opened: [URL] = []
        let first = model()
        (first.kind, first.text) = (.idea, "A darker look")
        first.add(picture: try #require(FeedbackMedia.encode(picture(), as: .png)))
        try await eventually("the picture is ready") { !first.isWorking }
        first.save()

        let second = model { opened.append($0) }
        #expect(second.text == "A darker look" && second.kind == .idea && second.attachments.count == 1)
        second.openGitHub()
        #expect(opened.count == 1 && fields(opened[0])["details"] == nil)
        #expect((board.readObjects(forClasses: [NSURL.self]) as? [URL])?.map(\.lastPathComponent) == ["picture-1.png"])
        #expect(board.types?.contains(Paster.ownType) == true)

        // jpy cannot know that it was sent.
        let third = model()
        #expect(third.draft.handedTo == .gitHub && third.text == "A darker look")
        third.finish()
        #expect(!FileManager.default.fileExists(atPath: folder.path) && model().draft == FeedbackDraft())
    }

    @Test func aLongTextGoesAlongAsAFile() throws {
        let model = model(), text = String(repeating: "It stops again. ", count: 900)
        model.text = text
        model.openGitHub()
        let files = try #require(board.readObjects(forClasses: [NSURL.self]) as? [URL])
        #expect(files.map(\.lastPathComponent) == ["feedback.txt"])
        #expect(try String(contentsOf: files[0], encoding: .utf8) == text)
        model.finish()
    }

    @Test func nothingIsHandedOverWithoutABrowser() {
        let model = model(opens: false)
        #expect(!model.canSend)
        model.text = "Hello"
        board.clearContents()
        board.setString("mine", forType: .string)
        model.openGitHub()
        #expect(model.draft.handedTo == nil && model.problem != nil && board.string(forType: .string) == "mine")
        model.finish()
    }

    @Test func aFailureNeverReplacesWhatSomebodyWrote() {
        let model = model()
        model.begin("Could not read your dates")
        #expect(model.kind == .bug && model.text == "Could not read your dates.\n")
        model.text = "Mine"
        model.begin("Could not read this note")
        #expect(model.text == "Mine")
        model.finish()
    }

    @Test func emailStaysAwayWithoutAnAddress() {
        #expect(FeedbackEmail.address.isEmpty && !model().offersEmail)
    }

    // MARK: Pictures and videos

    @Test func aPhotoLosesItsPlaceAndFits() throws {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, picture(3000), [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.9, kCGImagePropertyGPSLatitudeRef: "N"],
                                                                 kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "Phone"]] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        func properties(_ data: Data) -> [CFString: Any] { CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:] }
        #expect(properties(data as Data)[kCGImagePropertyGPSDictionary] != nil)
        let made = try FeedbackMedia.picture(data as Data)
        #expect(made.type == "jpg" && properties(made.data)[kCGImagePropertyGPSDictionary] == nil)
        #expect((properties(made.data)[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] == nil)
        #expect(try FeedbackMedia.picture(data as Data, limit: 100_000).data.count <= 100_000)
        #expect(throws: FeedbackMedia.Problem.unsupported) { try FeedbackMedia.picture(Data("text".utf8)) }
    }

    @Test func plansVideosToFit() throws {
        let short = try FeedbackVideo.plan(seconds: 5, hasSound: true, limit: FeedbackMedia.limit)
        #expect(short == .init(bitsPerSecond: 8_000_000, longestEdge: 1920))
        let minute = try FeedbackVideo.plan(seconds: 60, hasSound: true, limit: FeedbackMedia.limit)
        #expect(minute.longestEdge == 1280 && Double(minute.bitsPerSecond + 64_000) * 60 / 8 < Double(FeedbackMedia.limit))
        #expect(throws: FeedbackMedia.Problem.tooLong(minutes: 3)) { try FeedbackVideo.plan(seconds: 600, hasSound: true, limit: FeedbackMedia.limit) }
    }

    /// Two seconds of noise, which no encoder makes small by itself.
    private func film(to url: URL, seconds: Int = 2) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let place = AVMutableMetadataItem()
        (place.identifier, place.value) = (.quickTimeMetadataLocationISO6709, "+12.9716+077.5946/" as NSString)
        place.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
        writer.metadata = [place]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<(seconds * 60) {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            arc4random_buf(CVPixelBufferGetBaseAddress(pixels)!, CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 60))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    private func places(_ url: URL) async throws -> [AVMetadataItem] {
        AVMetadataItem.metadataItems(from: try await AVURLAsset(url: url).load(.metadata), filteredByIdentifier: .quickTimeMetadataLocationISO6709)
    }

    @Test func aVideoIsMadeSmallerAndLosesItsPlace() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "source.mov")
        try await film(to: source)
        #expect(try await !places(source).isEmpty)
        let size = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)

        #expect(try await FeedbackVideo.make(from: source, to: folder.appending(path: "same")) == "mov")
        #expect(try await places(folder.appending(path: "same.mov")).isEmpty)

        let limit = size / 3
        #expect(try await FeedbackVideo.make(from: source, to: folder.appending(path: "small"), limit: limit) == "mp4")
        let small = folder.appending(path: "small.mp4"), asset = AVURLAsset(url: small)
        #expect(try #require(try small.resourceValues(forKeys: [.fileSizeKey]).fileSize) <= limit)
        #expect(try await abs(asset.load(.duration).seconds - 2) < 0.2)
        #expect(try await places(small).isEmpty)
        #expect(await FeedbackMedia.preview(small) != nil)
    }

    @Test func pastesPicturesAndFilesButLeavesTextAlone() async throws {
        let model = model()
        board.clearContents()
        board.setString("words", forType: .string)
        #expect(!model.paste())
        board.clearContents()
        board.setData(FeedbackMedia.encode(picture(), as: .tiff), forType: .tiff)
        #expect(model.paste())
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let mine = URL.temporaryDirectory.appending(path: "My secret name \(UUID().uuidString).png")
        try FeedbackMedia.encode(picture(), as: .png)?.write(to: mine)
        defer { try? FileManager.default.removeItem(at: mine) }
        board.clearContents()
        board.writeObjects([mine as NSURL])
        #expect(model.paste())
        try await eventually("both are ready") { model.attachments.count == 2 && !model.isWorking }
        #expect(model.files.map(\.lastPathComponent).sorted() == ["picture-1.png", "picture-2.png"])
        model.add([URL(filePath: "/tmp/notes.pdf")])
        #expect(model.attachments.count == 2 && model.problem != nil)
        model.remove(model.attachments[0].id)
        #expect(model.files.count == 1 && FileManager.default.fileExists(atPath: mine.path))
        model.finish()
    }

    // MARK: Getting there

    @Test(arguments: ["feedback", "report a", "report a bug", "bug", "suggest an idea"])
    func searchFindsIt(query: String) {
        #expect(SettingsIndex.hits(for: "feedback").first?.row == "Feedback" && SettingsIndex.hits(for: "report a bug").first?.row == "Feedback")
        let quick = QuickModel(preferences: Preferences(defaults: nil))
        quick.perform = { _ in }
        quick.loadDemo()
        quick.query = query
        #expect(quick.sections.flatMap(\.items).first?.content == .command(.feedback))
    }

    /// Damaged, or written by a later jpy. The text and a pasted picture may be nowhere else.
    @Test func aDraftThatCannotBeReadIsNotDeleted() throws {
        let home = folder.appending(path: "home"), store = FeedbackStore(folder: home.appending(path: "feedback"))
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
        let draft = Data(#"{"kind":"praise","text":"Long and good","files":["picture-1.png"]}"#.utf8), picture = Data("picture".utf8)
        try draft.write(to: store.url("draft.json"))
        try picture.write(to: store.url("picture-1.png"))
        let model = FeedbackModel(store: store, world: .init(open: { _ in true }, pasteboard: { [board] in board }))
        model.save()
        model.text = "Another"
        model.save()
        model.finish()
        #expect(!FileManager.default.fileExists(atPath: store.folder.path))
        let left = (FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []).compactMap { try? Data(contentsOf: $0) }
        #expect(Set(left) == [draft, picture])
    }

    @Test func thePanelIsSpokenAndHasNoNamelessControls() {
        let model = model()
        model.text = "Hello"
        let items = AccessibilityTree.read(FeedbackView(model: model) {}, size: FeedbackView.size), labels = items.map(\.label)
        #expect(items.filter(\.lacksName).isEmpty)
        for label in ["Choose files…", "Add a picture of jpy", "Continue on GitHub"] { #expect(labels.contains(label), "\(labels)") }
        #expect(!labels.contains("Write an email…"))
        model.finish()
    }
}
