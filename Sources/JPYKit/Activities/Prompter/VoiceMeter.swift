import AVFoundation

/// How loud the microphone is, and nothing else about it.
protocol VoiceMeter: Sendable {
    /// Asks for the microphone if nobody has yet. Throws a `VoiceProblem`.
    func prepare() async throws
    /// A level in decibels for every `VoiceGate.step`, until the task reading the stream ends. An empty list first says that the microphone is on.
    func listen() -> AsyncThrowingStream<[Double], Error>
}

struct MicrophoneMeter: VoiceMeter {
    func prepare() async throws { try await AppleVoice.askForMicrophone() }

    func listen() -> AsyncThrowingStream<[Double], Error> {
        AsyncThrowingStream { continuation in
            let reader = LevelReader()
            let feed = MicrophoneFeed(onBuffer: { continuation.yield(reader.levels(of: $0)) }, onLost: { continuation.finish(throwing: VoiceProblem.noMicrophone) })
            // Starting takes longer than a frame.
            let task = Task.detached {
                do { try feed.start() } catch { return continuation.finish(throwing: error) }
                continuation.yield([])
                while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
                feed.stop()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Called from one audio thread at a time.
private final class LevelReader: @unchecked Sendable {
    private var loudness = Loudness(sampleRate: 48_000)
    private var rate = 48_000.0

    func levels(of buffer: AVAudioPCMBuffer) -> [Double] {
        guard let channels = buffer.floatChannelData else { return [] }
        if buffer.format.sampleRate != rate {
            rate = buffer.format.sampleRate
            loudness = Loudness(sampleRate: rate)
        }
        // On an interface with several inputs the voice can be on any of them.
        let count = Int(buffer.format.channelCount), step = buffer.stride
        return loudness.levels(of: (0..<Int(buffer.frameLength)).lazy.map { frame in (0..<count).reduce(Float(0)) { $0 + channels[$1][frame * step] } })
    }
}
