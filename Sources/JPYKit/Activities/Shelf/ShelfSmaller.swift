import AVFoundation
import PDFKit
import UniformTypeIdentifiers

/// Makes a smaller copy of a video, a PDF or a sound with what macOS has. The original is only read.
enum ShelfSmaller {
    enum Purpose: String, CaseIterable {
        case message, keep

        var title: String {
            switch self {
            case .message: "For a message"
            case .keep: "To keep"
            }
        }

        /// For picture and sound together, so a minute is about 15 MB or 38 MB.
        fileprivate var filmBits: Double { self == .message ? 2_000_000 : 5_000_000 }
        /// Every Mac, phone and PC plays the first. The second looks better at the same size.
        fileprivate var filmPreset: String { self == .message ? AVAssetExportPreset1280x720 : AVAssetExportPresetHEVC1920x1080 }
        /// A voice is as clear with one channel.
        fileprivate var soundBits: Int { self == .message ? 64_000 : 128_000 }
        fileprivate var channels: Int { self == .message ? 1 : 2 }
    }

    private enum Kind { case film, sound, document }

    /// The number is what the second jpy ends with.
    enum Trouble: Int32, Error {
        case failed = 10, unreadable, gone, protected, diskFull, notSmaller, wouldLose

        var text: String {
            switch self {
            case .failed: "Could not make it smaller"
            case .unreadable: "Could not read the file"
            case .gone: "The file is gone"
            case .protected: "Protected, so it stays as it is"
            case .diskFull: "Not enough space on the disk"
            case .notSmaller: "It would not get smaller"
            case .wouldLose: "It would lose text or parts"
            }
        }

        /// The rest is a reason to leave a file as it is.
        var isProblem: Bool { ![.protected, .notSmaller, .wouldLose].contains(self) }
    }

    /// Less than a tenth is not worth the loss in quality.
    private static let worthwhile = 0.9

    /// Only what AVFoundation opens on every Mac, so nothing is offered that cannot work.
    private static let kinds: [String: Kind] = ["mov": .film, "mp4": .film, "m4v": .film, "pdf": .document, "mp3": .sound, "m4a": .sound, "aac": .sound,
                                                "wav": .sound, "aif": .sound, "aiff": .sound, "caf": .sound, "flac": .sound]

    static func canChange(_ url: URL) -> Bool { kinds[url.pathExtension.lowercased()] != nil }

    static func size(of url: URL) -> Int64? {
        // Asked anew each time, because a URL remembers its first answer. Of a link it would be the size of the link.
        (try? FileManager.default.attributesOfItem(atPath: url.resolvingSymlinksInPath().path))?[.size] as? Int64
    }

    /// Slow, and a hostile file can make it slower still, so it belongs in a process of its own. Leaves one file in `folder`, named "out" with its type.
    static func make(_ purpose: Purpose, from source: URL, in folder: URL, progress: @escaping (Double) -> Void) async throws {
        guard let size = size(of: source) else { throw Trouble.gone }
        guard size > 0, let kind = kinds[source.pathExtension.lowercased()] else { throw Trouble.unreadable }
        do {
            let made: URL
            switch kind {
            case .film: made = try await film(purpose, from: source, of: size, in: folder, progress)
            case .sound: made = try await sound(purpose, from: AVURLAsset(url: source), of: size, in: folder, progress)
            case .document: made = try document(purpose, from: source, of: size, in: folder)
            }
            guard isWorthwhile(made, instead: size) else { throw Trouble.notSmaller }
        } catch { throw trouble(error, folder: folder, needed: size) }
    }

    private static func isWorthwhile(_ made: URL, instead size: Int64) -> Bool { Self.size(of: made).map { Double($0) < Double(size) * worthwhile } ?? false }

    /// PDFKit only says no, so the disk is asked too.
    private static func trouble(_ error: any Error, folder: URL, needed: Int64) -> Trouble {
        var next: NSError? = error as NSError
        while let error = next {
            switch (error.domain, error.code) {
            case (NSPOSIXErrorDomain, Int(ENOSPC)), (NSCocoaErrorDomain, CocoaError.fileWriteOutOfSpace.rawValue), (AVFoundationErrorDomain, AVError.diskFull.rawValue): return .diskFull
            case (AVFoundationErrorDomain, AVError.contentIsProtected.rawValue), (AVFoundationErrorDomain, AVError.contentIsNotAuthorized.rawValue): return .protected
            case (AVFoundationErrorDomain, AVError.fileFormatNotRecognized.rawValue), (AVFoundationErrorDomain, AVError.decodeFailed.rawValue): return .unreadable
            default: next = error.userInfo[NSUnderlyingErrorKey] as? NSError
            }
        }
        if let known = error as? Trouble, known != .failed { return known }
        let free = (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
        return free.map { Int64($0) < min(needed, 50_000_000) } == true ? .diskFull : .failed
    }

    // MARK: Video

    private static func film(_ purpose: Purpose, from source: URL, of size: Int64, in folder: URL, _ progress: (Double) -> Void) async throws -> URL {
        let asset = AVURLAsset(url: source), seconds = try await length(of: asset)
        // A film file can hold nothing but sound.
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else { return try await sound(purpose, from: asset, of: size, in: folder, progress) }
        let limit = seconds * purpose.filmBits / 8
        guard limit < Double(size) * worthwhile else { throw Trouble.notSmaller }
        guard let export = AVAssetExportSession(asset: asset, presetName: purpose.filmPreset) else { throw Trouble.failed }
        let target = folder.appending(path: "out.mp4")
        (export.outputURL, export.outputFileType, export.directoryForTemporaryFiles) = (target, .mp4, folder)
        // Sets how good the picture can be. The film keeps its length.
        export.fileLengthLimit = Int64(limit)
        export.shouldOptimizeForNetworkUse = true
        // Leaves out where it was filmed, as new pictures do.
        export.metadataItemFilter = .forSharing()
        export.exportAsynchronously {}
        while [.unknown, .waiting, .exporting].contains(export.status) {
            progress(Double(export.progress))
            try await Task.sleep(for: .milliseconds(250))
        }
        guard export.status == .completed else { throw export.error ?? Trouble.failed }
        guard try await isWhole(target, seconds) else { throw Trouble.failed }
        return target
    }

    private static func length(of asset: AVURLAsset) async throws -> Double {
        guard let (duration, isProtected) = try? await asset.load(.duration, .hasProtectedContent) else { throw Trouble.unreadable }
        if isProtected { throw Trouble.protected }
        // A damaged file can say it has no length, or one of a thousand years.
        guard duration.seconds.isFinite, (0.01..<1_000_000).contains(duration.seconds) else { throw Trouble.unreadable }
        return duration.seconds
    }

    private static func isWhole(_ file: URL, _ seconds: Double) async throws -> Bool {
        try await AVURLAsset(url: file).load(.duration).seconds > seconds - max(1, seconds * 0.01)
    }

    // MARK: Sound

    /// The export for sound knows one quality only, which is larger than most files people have.
    private static func sound(_ purpose: Purpose, from asset: AVURLAsset, of size: Int64, in folder: URL, _ progress: (Double) -> Void) async throws -> URL {
        let seconds = try await length(of: asset), tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw Trouble.unreadable }
        guard seconds * Double(purpose.soundBits) / 8 < Double(size) * worthwhile else { throw Trouble.notSmaller }
        let reader = try AVAssetReader(asset: asset), target = folder.appending(path: "out.m4a"), writer = try AVAssetWriter(outputURL: target, fileType: .m4a)
        // One rate for all, because the encoder raises an exception where rate and quality do not go together.
        let shape: [String: Any] = [AVSampleRateKey: 44_100, AVNumberOfChannelsKey: purpose.channels]
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: shape.merging([
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ]) { $1 })
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: shape.merging([AVFormatIDKey: kAudioFormatMPEG4AAC, AVEncoderBitRateKey: purpose.soundBits]) { $1 })
        guard reader.canAdd(output), writer.canAdd(input) else { throw Trouble.failed }
        reader.add(output)
        writer.add(input)
        writer.metadata = try await asset.load(.commonMetadata).filter { [.commonKeyTitle, .commonKeyArtist, .commonKeyAlbumName].contains($0.commonKey) }
        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? Trouble.failed }
        writer.startSession(atSourceTime: .zero)
        while writer.status == .writing {
            guard input.isReadyForMoreMediaData else {
                try await Task.sleep(for: .milliseconds(5))
                continue
            }
            guard let sample = output.copyNextSampleBuffer() else { break }
            progress(CMSampleBufferGetPresentationTimeStamp(sample).seconds / seconds)
            input.append(sample)
        }
        guard reader.status == .completed else { throw writer.error ?? reader.error ?? Trouble.failed }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Trouble.failed }
        guard try await isWhole(target, seconds) else { throw Trouble.unreadable }
        return target
    }

    // MARK: PDF

    /// Only the pictures change. For a message they get 144 pixels per inch, which is sharp on a screen. To keep, they stay as large as they are.
    private static func document(_ purpose: Purpose, from source: URL, of size: Int64, in folder: URL) throws -> URL {
        guard let old = PDFDocument(url: source) else { throw Trouble.unreadable }
        guard !old.isLocked else { throw Trouble.protected }
        guard old.pageCount > 0, let catalog = old.documentRef?.catalog else { throw Trouble.unreadable }
        guard !losesParts(catalog) else { throw Trouble.wouldLose }
        let target = folder.appending(path: "out.pdf")
        var options: [PDFDocumentWriteOption: Any] = [.saveImagesAsJPEGOption: true]
        if purpose == .message { options[.optimizeImagesForScreenOption] = true }
        guard old.write(to: target, withOptions: options), let new = PDFDocument(url: target) else { throw Trouble.failed }
        // Asked here too, because the pages take longest.
        guard isWorthwhile(target, instead: size) else { throw Trouble.notSmaller }
        guard new.pageCount == old.pageCount else { throw Trouble.wouldLose }
        for index in 0..<old.pageCount {
            guard autoreleasepool(invoking: { isSame(old.page(at: index), new.page(at: index)) }) else { throw Trouble.wouldLose }
        }
        return target
    }

    /// macOS drops these without a word: signatures, attached files, and which layers are hidden.
    private static func losesParts(_ catalog: CGPDFDictionaryRef) -> Bool {
        func dictionary(_ key: String, in parent: CGPDFDictionaryRef?) -> CGPDFDictionaryRef? {
            var found: CGPDFDictionaryRef?
            return parent.map { CGPDFDictionaryGetDictionary($0, key, &found) } == true ? found : nil
        }
        var signatures: CGPDFInteger = 0, hidden: CGPDFArrayRef?, base: UnsafePointer<CChar>?
        if let form = dictionary("AcroForm", in: catalog), CGPDFDictionaryGetInteger(form, "SigFlags", &signatures), signatures != 0 { return true }
        if dictionary("EmbeddedFiles", in: dictionary("Names", in: catalog)) != nil || dictionary("Collection", in: catalog) != nil { return true }
        guard let layers = dictionary("D", in: dictionary("OCProperties", in: catalog)) else { return false }
        if CGPDFDictionaryGetArray(layers, "OFF", &hidden), let hidden, CGPDFArrayGetCount(hidden) > 0 { return true }
        return CGPDFDictionaryGetName(layers, "BaseState", &base) && base.map { String(cString: $0) } == "OFF"
    }

    /// Some scripts, such as Hindi and Thai, can come out of macOS as other letters that still look right.
    private static func isSame(_ old: PDFPage?, _ new: PDFPage?) -> Bool {
        guard let old, let new else { return false }
        func letters(_ page: PDFPage) -> String { (page.string ?? "").filter { !$0.isWhitespace } }
        func links(_ page: PDFPage) -> [String] { page.annotations.map { "\($0.type ?? "") \($0.url?.absoluteString ?? "")" } }
        return letters(old) == letters(new) && links(old) == links(new) && old.rotation == new.rotation && old.bounds(for: .cropBox) == new.bounds(for: .cropBox)
    }
}
