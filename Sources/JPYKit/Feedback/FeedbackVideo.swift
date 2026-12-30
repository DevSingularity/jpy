import AVFoundation

/// Copies a video, smaller when it has to be.
enum FeedbackVideo {
    struct Plan: Equatable {
        var bitsPerSecond: Int
        var longestEdge: CGFloat
    }

    private static let soundBits = 64_000
    /// Under this, even a small picture of a screen cannot be read.
    private static let leastBits = 300_000

    /// Fills most of the space there is. The rest is for the container and for an encoder that misses its mark.
    static func plan(seconds: Double, hasSound: Bool, limit: Int) throws -> Plan {
        // A damaged file can say that it has no length at all.
        guard seconds.isFinite else { throw FeedbackMedia.Problem.unsupported }
        let sound = hasSound ? soundBits : 0
        let bits = Int(Double(limit) * 8 * 0.88 / max(seconds, 1)) - sound
        guard bits >= leastBits else {
            throw FeedbackMedia.Problem.tooLong(minutes: max(1, limit * 8 * 88 / 100 / (leastBits + soundBits) / 60))
        }
        return Plan(bitsPerSecond: min(bits, 8_000_000), longestEdge: bits >= 2_500_000 ? 1920 : bits >= 900_000 ? 1280 : 960)
    }

    /// Returns the type of the file it wrote to `target`, which comes without one.
    static func make(from source: URL, to target: URL, limit: Int = FeedbackMedia.limit) async throws -> String {
        let asset = AVURLAsset(url: source)
        guard let video = try? await asset.loadTracks(withMediaType: .video).first else { throw FeedbackMedia.Problem.unsupported }
        let size = (try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? .max, type = source.pathExtension.lowercased()
        if size <= limit, let container = ["mp4": AVFileType.mp4, "mov": .mov][type], await copy(asset, to: target.appendingPathExtension(type), as: container, limit: limit) { return type }
        let seconds = try await asset.load(.duration).seconds, sound = try await asset.loadTracks(withMediaType: .audio).first
        var plan = try plan(seconds: seconds, hasSound: sound != nil, limit: limit)
        let file = target.appendingPathExtension("mp4")
        for _ in 0..<3 {
            do { try await Encoder(asset, video, sound, plan).write(to: file) } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
            if fileSize(file) <= limit { return "mp4" }
            plan.bitsPerSecond = plan.bitsPerSecond * 2 / 3
        }
        try? FileManager.default.removeItem(at: file)
        throw FeedbackMedia.Problem.tooLarge
    }

    private static func fileSize(_ url: URL) -> Int { ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int) ?? .max }

    /// The same picture and sound and nothing else: no place, names, titles or other tracks.
    private static func copy(_ asset: AVAsset, to url: URL, as type: AVFileType, limit: Int) async -> Bool {
        guard let bare = try? await bare(asset), let export = AVAssetExportSession(asset: bare, presetName: AVAssetExportPresetPassthrough), export.supportedFileTypes.contains(type) else { return false }
        (export.outputURL, export.outputFileType) = (url, type)
        try? FileManager.default.removeItem(at: url)
        await export.export()
        if export.status == .completed, fileSize(url) <= limit { return true }
        try? FileManager.default.removeItem(at: url)
        return false
    }

    private static func bare(_ asset: AVAsset) async throws -> AVAsset {
        let bare = AVMutableComposition()
        for track in try await asset.load(.tracks) where [.video, .audio].contains(track.mediaType) {
            let range = try await track.load(.timeRange), new = bare.addMutableTrack(withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid)
            try new?.insertTimeRange(range, of: track, at: range.start)
            new?.preferredTransform = try await track.load(.preferredTransform)
        }
        return bare
    }

    /// H.264 with a set size, which every browser plays and no export preset offers.
    private struct Encoder: @unchecked Sendable {
        let reader: AVAssetReader
        let video: AVAssetReaderTrackOutput
        let sound: AVAssetReaderAudioMixOutput?
        let settings: [String: Any]
        let transform: CGAffineTransform

        init(_ asset: AVAsset, _ track: AVAssetTrack, _ soundTrack: AVAssetTrack?, _ plan: Plan) async throws {
            let natural = try await track.load(.naturalSize)
            transform = try await track.load(.preferredTransform)
            reader = try AVAssetReader(asset: asset)
            video = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange])
            reader.add(video)
            sound = soundTrack.map { AVAssetReaderAudioMixOutput(audioTracks: [$0], audioSettings: [AVFormatIDKey: kAudioFormatLinearPCM]) }
            sound.map(reader.add)
            let scale = min(1, plan.longestEdge / max(natural.width, natural.height, 1))
            // The encoder takes even sizes only.
            func even(_ length: CGFloat) -> Int { max(2, Int(length * scale / 2) * 2) }
            settings = [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: even(natural.width), AVVideoHeightKey: even(natural.height),
                        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: plan.bitsPerSecond, AVVideoMaxKeyFrameIntervalDurationKey: 4]]
        }

        func write(to url: URL) async throws {
            try? FileManager.default.removeItem(at: url)
            let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
            writer.shouldOptimizeForNetworkUse = true
            let picture = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
            picture.transform = transform
            writer.add(picture)
            var lanes: [(from: AVAssetReaderOutput, to: AVAssetWriterInput)] = [(video, picture)]
            if let sound {
                let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: 44_100, AVEncoderBitRateKey: soundBits])
                writer.add(input)
                lanes.append((sound, input))
            }
            guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? FeedbackMedia.Problem.unsupported }
            writer.startSession(atSourceTime: .zero)
            var last = -Double.infinity
            while !lanes.isEmpty {
                guard !Task.isCancelled, writer.status == .writing else {
                    reader.cancelReading()
                    writer.cancelWriting()
                    throw writer.error ?? CancellationError()
                }
                var isWaiting = true
                for (index, lane) in lanes.enumerated().reversed() where lane.to.isReadyForMoreMediaData {
                    isWaiting = false
                    guard let sample = lane.from.copyNextSampleBuffer() else {
                        lane.to.markAsFinished()
                        lanes.remove(at: index)
                        continue
                    }
                    if lane.to === picture {
                        // Thirty pictures a second are enough to see a bug.
                        let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                        guard time - last > 1.0 / 31 else { continue }
                        last = time
                    }
                    lane.to.append(sample)
                }
                if isWaiting { try? await Task.sleep(for: .milliseconds(3)) }
            }
            guard reader.status == .completed else { throw reader.error ?? FeedbackMedia.Problem.unsupported }
            await writer.finishWriting()
            if writer.status != .completed { throw writer.error ?? FeedbackMedia.Problem.unsupported }
        }
    }
}
