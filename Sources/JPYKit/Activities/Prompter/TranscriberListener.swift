import AVFoundation
import Speech

/// Recognition on macOS 26 and later. It has no time limit.
@available(macOS 26, *)
enum TranscriberListener {
    /// nil when the model is not on this Mac. Nothing is downloaded here.
    static func installedLocale(for locale: Locale) async -> Locale? {
        guard SpeechTranscriber.isAvailable, let match = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
              await SpeechTranscriber.installedLocales.contains(where: { $0.identifier(.bcp47) == match.identifier(.bcp47) })
        else { return nil }
        return match
    }

    /// Runs until the task is cancelled or recognition fails.
    static func run(locale: Locale, hints: [String], onEvent: @escaping @Sendable (VoiceEvent) -> Void) async throws {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings[.general] = hints
        try await analyzer.setContext(context)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw VoiceProblem.stopped }

        let (input, audio) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let converter = SpeechAudioConverter(to: format)
        let lost = Flag()
        let feed = MicrophoneFeed(onBuffer: { buffer in
            if let converted = converter.convert(buffer) { audio.yield(AnalyzerInput(buffer: converted)) }
        }, onLost: {
            lost.raise()
            Task { await analyzer.cancelAndFinishNow() }
        })
        try await analyzer.start(inputSequence: input)
        let outcome: Result<Void, Error>
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try feed.start()
                onEvent(.ready)
                var stretch = 0
                for try await result in transcriber.results {
                    let words = ScriptText.words(in: String(result.text.characters))
                    if !words.isEmpty { onEvent(.heard(Heard(stretch: stretch, words: words))) }
                    if result.isFinal { stretch += 1 }
                }
            } onCancel: {
                feed.stop()
                Task { await analyzer.cancelAndFinishNow() }
            }
            outcome = .failure(VoiceProblem.stopped)
        } catch {
            outcome = .failure(error)
        }
        feed.stop()
        audio.finish()
        await analyzer.cancelAndFinishNow()
        if lost.isRaised { throw VoiceProblem.noMicrophone }
        try outcome.get()
    }

    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isRaised: Bool { lock.withLock { value } }
        func raise() { lock.withLock { value = true } }
    }
}

/// Converts microphone audio to what the recognizer wants. Called from one audio thread at a time.
final class SpeechAudioConverter: @unchecked Sendable {
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?

    init(to format: AVAudioFormat) { self.format = format }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none
        }
        let frames = AVAudioFrameCount((Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate).rounded(.up)) + 16
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        var isUsed = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            status.pointee = isUsed ? .noDataNow : .haveData
            defer { isUsed = true }
            return isUsed ? nil : buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }
}
