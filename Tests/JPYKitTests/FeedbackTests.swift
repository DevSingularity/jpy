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

    @Test func anAttachedPictureHasRoomToRemoveIt() async throws {
        let model = model()
        defer { model.finish() }
        model.add(picture: try #require(FeedbackMedia.encode(picture(), as: .png)))
        try await eventually("the picture is ready") { !model.isWorking }
        let items = AccessibilityTree.read(FeedbackView(model: model, close: {}), size: FeedbackView.size)
        let remove = try #require(items.first { $0.role == "AXButton" && $0.label == "Remove picture" })
        #expect(min(remove.frame.width, remove.frame.height) >= 24)
    }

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
        let said = AccessibilityTree.read(FeedbackView(model: model) {}, size: FeedbackView.size).map { $0.label + $0.value }
        #expect(said.contains { $0.contains("feedback.txt") }, "A file nobody added has to be named")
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

    /// Nothing but the arrangement and the look of this person reaches the picture of jpy.
    @Test func thePictureOfJpyIsDrawnWithSampleData() {
        let mine = PreferenceValues(), secret = "Secret Street"
        var values = mine
        values.pages = [Page(left: .weather, right: .notes)]
        values.appearanceOptions = Look.mono.options
        values.places = [Place(name: secret, region: secret, latitude: 1, longitude: 2)]
        (values.scriptCommand, values.clocks, values.pullsRepositories) = ("cat /Users/me/token", ["Asia/Kolkata"], ["acme/secret"])
        (values.weatherOptions.placeNames, values.devicesOptions.names) = ([values.places[0].id: secret], ["1": secret])
        values.addSetup(named: secret)
        var picture = FeedbackPicture.values(like: values)
        #expect(picture.pages == values.pages && picture.appearanceOptions == values.appearanceOptions)
        (picture.pages, picture.appearanceOptions) = (mine.pages, mine.appearanceOptions)
        #expect(picture == mine)
    }

    @Test func plansVideosToFit() throws {
        let short = try FeedbackVideo.plan(seconds: 5, hasSound: true, limit: FeedbackMedia.limit)
        #expect(short == .init(bitsPerSecond: 8_000_000, longestEdge: 1920))
        let minute = try FeedbackVideo.plan(seconds: 60, hasSound: true, limit: FeedbackMedia.limit)
        #expect(minute.longestEdge == 1280 && Double(minute.bitsPerSecond + 64_000) * 60 / 8 < Double(FeedbackMedia.limit))
        #expect(throws: FeedbackMedia.Problem.tooLong(minutes: 3)) { try FeedbackVideo.plan(seconds: 600, hasSound: true, limit: FeedbackMedia.limit) }
    }

    /// Two seconds of noise, which no encoder makes small by itself.
    private func film(to url: URL, seconds: Int = 2, notes: [String] = []) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let place = AVMutableMetadataItem()
        (place.identifier, place.value) = (.quickTimeMetadataLocationISO6709, "+12.9716+077.5946/" as NSString)
        place.dataType = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709 as String
        func item(_ identifier: AVMetadataIdentifier, _ text: String) -> AVMutableMetadataItem {
            let item = AVMutableMetadataItem()
            (item.identifier, item.value, item.dataType) = (identifier, text as NSString, kCMMetadataBaseDataType_UTF8 as String)
            return item
        }
        writer.metadata = [place] + notes.flatMap { note in
            [.quickTimeMetadataTitle, .quickTimeMetadataAuthor, .quickTimeMetadataComment, .quickTimeMetadataDescription, .quickTimeMetadataSoftware, .quickTimeUserDataFullName, .quickTimeUserDataComment].map { item($0, note) }
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 640, AVVideoHeightKey: 360,
                                                                           AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000]])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        input.metadata = notes.map { item(.quickTimeUserDataTrackName, $0) }
        writer.add(input)
        var timed: AVAssetWriterInputMetadataAdaptor?
        if !notes.isEmpty {
            var format: CMFormatDescription?
            CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [
                [kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: AVMetadataIdentifier.quickTimeMetadataComment.rawValue,
                 kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: kCMMetadataBaseDataType_UTF8],
            ] as CFArray, formatDescriptionOut: &format)
            let track = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
            writer.add(track)
            timed = AVAssetWriterInputMetadataAdaptor(assetWriterInput: track)
        }
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        timed?.append(AVTimedMetadataGroup(items: notes.map { item(.quickTimeMetadataComment, $0) }, timeRange: CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 1))))
        timed?.assetWriterInput.markAsFinished()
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

    /// The notes other apps leave in a moving picture: a comment, and a block with the place, the author and the file it came from.
    @Test func aMovingPictureKeepsMovingAndLosesItsNotes() throws {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 3, nil))
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for size in [40, 40, 40] { CGImageDestinationAddImage(destination, picture(size), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary) }
        #expect(CGImageDestinationFinalize(destination))
        let secret = "/Users/secret/Home.psd 12.9716"
        var bytes = data as Data
        let table = bytes[10] & 0x80 == 0 ? 0 : 3 << (Int(bytes[10] & 7) + 1)
        let note = Data([0x21, 0xFE, UInt8(secret.utf8.count)]) + Data(secret.utf8) + Data([0])
        let xmp = Data([0x21, 0xFF, 11]) + Data("XMP DataXMP".utf8) + Data([UInt8(secret.utf8.count)]) + Data(secret.utf8) + Data([0])
        bytes.insert(contentsOf: note + xmp, at: 13 + table)

        let made = try FeedbackMedia.picture(bytes)
        #expect(made.type == "gif" && made.data.range(of: Data("secret".utf8)) == nil)
        let source = try #require(CGImageSourceCreateWithData(made.data as CFData, nil))
        #expect(CGImageSourceGetCount(source) == 3 && CGImageSourceCreateImageAtIndex(source, 2, nil)?.width == 40)
        #expect(((CGImageSourceCopyProperties(source, nil) as? [CFString: Any])?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount] as? Int == 0)
        // Cut off in the middle, or with more after its end.
        for cut in stride(from: 6, to: bytes.count, by: 7) { _ = try? FeedbackMedia.picture(bytes.prefix(cut)) }
        #expect(try FeedbackMedia.picture(bytes + Data(secret.utf8)).data.range(of: Data("secret".utf8)) == nil)
    }

    /// Apps write the name of the file, its author and what it was made from into a video. Phones write the place a second time, beside the picture.
    @Test func nothingElseIsInAVideo() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appending(path: "source.mov")
        try await film(to: source, notes: ["/Users/secret/Desktop/Salary.mov"])
        #expect(try Data(contentsOf: source).range(of: Data("secret".utf8)) != nil)
        #expect(try await FeedbackVideo.make(from: source, to: folder.appending(path: "same")) == "mov")
        let size = try #require(try source.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(try await FeedbackVideo.make(from: source, to: folder.appending(path: "small"), limit: size / 3) == "mp4")
        for name in ["same.mov", "small.mp4"] {
            let url = folder.appending(path: name)
            #expect(try Data(contentsOf: url).range(of: Data("secret".utf8)) == nil, "\(name)")
            let kinds = try await AVURLAsset(url: url).load(.tracks).map(\.mediaType)
            #expect(kinds == [.video], "\(name)")
        }
    }

    @Test func aVideoThatIsBrokenSaysSo() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let whole = folder.appending(path: "whole.mov"), model = model()
        try await film(to: whole, seconds: 1)
        let data = try Data(contentsOf: whole)
        // Without a time scale, its length is not a number.
        var timeless = data
        let scale = try #require(data.range(of: Data("mvhd".utf8))).upperBound + 12
        timeless.replaceSubrange(scale..<scale + 4, with: Data(count: 4))
        for (index, part) in [Data(), data.prefix(data.count / 2), data.suffix(data.count / 2), timeless].enumerated() {
            let url = folder.appending(path: "broken\(index).m4v")
            try part.write(to: url)
            model.add([url])
        }
        try await eventually("all of them have an answer") { !model.isWorking }
        #expect(model.attachments.count == 4 && model.files.isEmpty)
        #expect(model.attachments.allSatisfy { if case .failed = $0.state { true } else { false } })
        model.finish()
    }

    /// Nothing is written yet, so an empty draft would be cleared away together with the video being made.
    @Test func anEmptyDraftWaitsForItsVideo() async throws {
        let source = URL.temporaryDirectory.appending(path: "jpy-source-\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: source) }
        try await film(to: source)
        let model = model()
        model.add([source])
        model.kind = .idea
        while model.isWorking { model.save(); try await Task.sleep(for: .milliseconds(2)) }
        #expect(model.attachments.map(\.state) == [.ready] && model.files.count == 1)
        #expect(FileManager.default.fileExists(atPath: try #require(model.files.first).path))
        model.finish()
    }

    @Test func aRemovedVideoIsNoLongerWorkedOn() async throws {
        // Not a type that is only copied.
        let source = URL.temporaryDirectory.appending(path: "jpy-source-\(UUID().uuidString).m4v"), model = model()
        defer { try? FileManager.default.removeItem(at: source) }
        try await film(to: source, seconds: 3)
        model.text = "Keeps the folder"
        let clock = ContinuousClock(), started = clock.now
        model.add([source])
        try await eventually("it is made") { !model.isWorking }
        let whole = started.duration(to: clock.now)
        model.remove(model.attachments[0].id)
        func files() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("video") } }
        // Other work on this Mac can slow one try down, but not all of them.
        var isStopped = false
        for _ in 0..<5 where !isStopped {
            model.add([source])
            try await eventually("it is being made") { !files().isEmpty }
            try await Task.sleep(for: .milliseconds(50))
            let removed = clock.now
            model.remove(model.attachments[0].id)
            try await eventually("nothing is left") { files().isEmpty }
            isStopped = removed.duration(to: clock.now) < whole / 2
        }
        #expect(isStopped)
        model.finish()
    }

    /// What is in the folder the moment jpy quits: the draft, what was ready, and halves of what was not.
    private func quit(_ model: FeedbackModel) throws -> FeedbackStore {
        model.save()
        let next = FeedbackStore(folder: folder.appending(path: "next"))
        try FileManager.default.createDirectory(at: next.folder, withIntermediateDirectories: true)
        for name in ["draft.json"] + model.attachments.filter({ $0.state == .ready }).compactMap(\.name) {
            try FileManager.default.copyItem(at: folder.appending(path: name), to: next.url(name))
        }
        for half in ["video-1", "video-1.mp4"] { try Data("half".utf8).write(to: next.url(half)) }
        return next
    }

    private func said(_ model: FeedbackModel) -> [String] { AccessibilityTree.read(FeedbackView(model: model) {}, size: FeedbackView.size).map { $0.label + $0.value } }

    @Test func aVideoStillBeingMadeGoesOnTheNextTime() async throws {
        let source = URL.temporaryDirectory.appending(path: "Holiday \(UUID().uuidString).m4v"), first = model()
        defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
        try await film(to: source, seconds: 2)
        first.text = "See the video"
        first.add([source])
        first.add(picture: try #require(FeedbackMedia.encode(picture(), as: .png)))
        try await eventually("the picture is ready") { first.attachments[1].state == .ready }
        #expect(first.attachments[0].state == .working)
        let store = try quit(first)

        let second = FeedbackModel(store: store)
        #expect(second.text == "See the video" && second.attachments.map(\.state) == [.working, .ready], "\(second.attachments.map(\.state))")
        #expect(said(second).contains("Video, being prepared"))
        try await eventually("it is made") { !second.isWorking }
        #expect(second.files.map(\.lastPathComponent) == ["video-1.mp4", "picture-1.png"] || second.files.map(\.lastPathComponent) == ["video-1.m4v", "picture-1.png"], "\(second.files)")
        #expect(second.attachments.map(\.state) == [.ready, .ready])
        let kept = try String(contentsOf: store.url("draft.json"), encoding: .utf8)
        #expect(!kept.contains("Holiday"), "Its name is not kept longer than needed")
        #expect(try FileManager.default.contentsOfDirectory(atPath: store.folder.path).count == 3)
    }

    @Test func anOriginalThatIsGoneIsNamed() async throws {
        let source = URL.temporaryDirectory.appending(path: "Holiday \(UUID().uuidString).m4v"), first = model()
        defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: folder) }
        try await film(to: source, seconds: 2)
        first.add([source])
        let store = try quit(first)
        try FileManager.default.removeItem(at: source)
        // Says so again until somebody takes it out.
        for _ in 0..<2 {
            let next = FeedbackModel(store: store)
            #expect(!next.isWorking && said(next).contains { $0.contains(source.lastPathComponent) }, "\(said(next))")
            next.save()
        }
        var opened: [URL] = []
        var world = FeedbackModel.World()
        (world.open, world.pasteboard) = ({ opened.append($0); return true }, { [board] in board })
        let last = FeedbackModel(store: store, world: world)
        last.text = "Without it"
        last.openGitHub()
        #expect(opened.count == 1 && last.files.isEmpty && !opened[0].absoluteString.contains("Holiday"))
        last.keepEditing()
        for item in last.attachments { last.remove(item.id) }
        last.save()
        #expect(FeedbackModel(store: store).attachments.isEmpty)
    }

    @Test func aDraftFromBeforeStillOpens() throws {
        let store = FeedbackStore(folder: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"addsDetails":false,"files":[],"kind":"idea","text":"Mine"}"#.utf8).write(to: store.url("draft.json"))
        #expect(store.load() == FeedbackDraft(kind: .idea, text: "Mine", addsDetails: false))
    }

    /// More than the Mac has cores. All at once they took every thread and waited for each other forever.
    @Test func manyVideosAllGetMade() async throws {
        let source = URL.temporaryDirectory.appending(path: "jpy-source-\(UUID().uuidString).m4v"), model = model()
        defer { try? FileManager.default.removeItem(at: source) }
        try await film(to: source, seconds: 1)
        let count = ProcessInfo.processInfo.activeProcessorCount + 2
        model.add(Array(repeating: source, count: count))
        // One that was taken out does not hold up the ones behind it.
        model.remove(model.attachments[1].id)
        try await eventually("all are made") { !model.isWorking }
        #expect(model.attachments.map(\.state) == Array(repeating: .ready, count: count - 1) && Set(model.files).count == count - 1)
        model.finish()
    }

    @Test func twentyFilesKeepTheirOrder() async throws {
        let from = URL.temporaryDirectory.appending(path: "jpy-many-\(UUID().uuidString)"), model = model()
        try FileManager.default.createDirectory(at: from, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: from) }
        let urls = try (1...20).map { number in
            let url = from.appending(path: "Secret \(number).png")
            try #require(FeedbackMedia.encode(picture(number * 10), as: .png)).write(to: url)
            return url
        }
        model.text = "Many"
        model.add(urls)
        try await eventually("all are ready") { !model.isWorking }
        model.openGitHub()
        let sent = try #require(board.readObjects(forClasses: [NSURL.self]) as? [URL])
        #expect(sent == model.files && Set(sent.map(\.lastPathComponent)).count == 20)
        #expect(sent.map { CGImageSourceCreateWithURL($0 as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }?.width } == (1...20).map { $0 * 10 })
        model.finish()
    }

    @Test func aFullDiskIsNotTheFaultOfThePicture() async throws {
        let disk = try TinyDisk(), model = FeedbackModel(store: FeedbackStore(folder: disk.folder.appending(path: "feedback")))
        try disk.fill()
        model.add(picture: try #require(FeedbackMedia.encode(picture(400), as: .png)))
        try await eventually("it has an answer") { !model.isWorking }
        guard case .failed(let reason) = model.attachments[0].state else { return #expect(Bool(false), "It cannot be kept") }
        #expect(reason.contains("space"), "\(reason)")
        model.text = "Stays in the window"
        model.save()
        #expect(model.saveProblem != nil && model.text == "Stays in the window")
        try disk.makeRoom()
        model.save()
        #expect(FeedbackStore(folder: disk.folder.appending(path: "feedback")).load().text == "Stays in the window")
        #expect(model.saveProblem == nil)
    }

    /// Command V in a field for text must not write where the files are.
    @Test func theClipboardHasNoPathToPasteAsText() async throws {
        let model = model()
        model.text = "See the picture"
        model.add(picture: try #require(FeedbackMedia.encode(picture(), as: .png)))
        try await eventually("it is ready") { !model.isWorking }
        model.openGitHub()
        #expect(board.string(forType: .string).map { !$0.contains("/") } ?? true, "\(board.string(forType: .string) ?? "")")
        model.finish()
    }

    /// Pasting a copied document would write its path or name into the text.
    @Test func otherFilesAreRefusedAndNotWrittenAsAPath() {
        let model = model()
        board.clearContents()
        board.writeObjects([URL(filePath: "/Users/secret/Salary.pdf") as NSURL])
        #expect(model.paste() && model.attachments.isEmpty && model.problem != nil)
        board.clearContents()
        board.writeObjects([URL(string: "https://example.com/a")! as NSURL])
        #expect(!model.paste(), "A link is text")
    }

    // MARK: The way out

    /// "Continue on GitHub" goes away when it is clicked. A second click must not land on the button that throws everything away.
    @Test func aDoubleClickDoesNotThrowTheDraftAway() async throws {
        let model = model()
        model.text = "It took me an hour to write this"
        model.openGitHub()
        func end() -> AXItem? { AccessibilityTree.read(FeedbackView(model: model) {}, size: FeedbackView.size).first { $0.label == "I sent it" } }
        #expect(try #require(end()).isEnabled == false)
        for _ in 0..<40 where end()?.isEnabled == false { try await Task.sleep(for: .milliseconds(100)) }
        #expect(end()?.isEnabled == true)
        model.finish()
        #expect(model.draft == FeedbackDraft())
    }

    @Test func theSameFailureIsSaidOnce() async throws {
        let model = model()
        for _ in 0..<20 { model.add(picture: Data("no picture".utf8)) }
        try await eventually("all have an answer") { !model.isWorking }
        let texts = AccessibilityTree.read(FeedbackView(model: model) {}, size: FeedbackView.size).map { $0.label + $0.value }
        #expect(texts.filter { $0.contains("Only pictures and videos can be added.") }.count == 1, "\(texts)")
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
        for label in ["Choose files…", "Add a picture of my layout", "Continue on GitHub"] { #expect(labels.contains(label), "\(labels)") }
        #expect(!labels.contains("Write an email…"))
        model.finish()
    }
}
