import Speech

/// Recognition before macOS 26. Requests are renewed between sentences, so their time limit never shows.
final class DictationListener: @unchecked Sendable {
    private let recognizer: SFSpeechRecognizer
    private let hints: [String]
    private let onEvent: @Sendable (VoiceEvent) -> Void
    /// Everything below is only touched here.
    private let queue = DispatchQueue(label: "jpy.prompter.dictation")
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stretch = 0
    private var startedAt = Date()
    private var lastWordAt = Date()
    private var failures = 0
    private var end: CheckedContinuation<Void, Error>?

    private init(recognizer: SFSpeechRecognizer, hints: [String], onEvent: @escaping @Sendable (VoiceEvent) -> Void) {
        self.recognizer = recognizer
        self.hints = hints
        self.onEvent = onEvent
        let operations = OperationQueue()
        operations.underlyingQueue = queue
        recognizer.queue = operations
    }

    /// Runs until the task is cancelled or recognition gives up.
    static func run(locale: Locale, hints: [String], onEvent: @escaping @Sendable (VoiceEvent) -> Void) async throws {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else { throw VoiceProblem.stopped }
        let listener = DictationListener(recognizer: recognizer, hints: hints, onEvent: onEvent)
        let feed = MicrophoneFeed(onBuffer: { listener.append($0) }, onLost: { listener.finish(VoiceProblem.noMicrophone) })
        listener.queue.sync { listener.renew() }
        defer { listener.finish(nil) }
        try feed.start()
        defer { feed.stop() }
        onEvent(.ready)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                listener.queue.async {
                    guard listener.request != nil else { return continuation.resume(throwing: VoiceProblem.stopped) }
                    listener.end = continuation
                }
            }
        } onCancel: { listener.finish(nil) }
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        queue.async { [self] in
            guard let request else { return }
            request.append(buffer)
            if SessionPolicy.shouldRenew(age: -startedAt.timeIntervalSinceNow, sinceLastWord: -lastWordAt.timeIntervalSinceNow) { renew() }
        }
    }

    private func finish(_ problem: VoiceProblem?) {
        queue.async { [self] in
            task?.cancel()
            task = nil
            request = nil
            if let problem { end?.resume(throwing: problem) } else { end?.resume() }
            end = nil
        }
    }

    private func renew() {
        // Without it, a request may send audio to Apple even when told not to.
        guard recognizer.supportsOnDeviceRecognition else { return finish(.languageMissing("This language")) }
        request?.endAudio()
        stretch += 1
        startedAt = Date()
        lastWordAt = startedAt
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = hints
        self.request = request
        task = recognizer.recognitionTask(with: request) { [weak self, stretch] result, error in
            self?.handle(result, error, in: stretch)
        }
    }

    private func handle(_ result: SFSpeechRecognitionResult?, _ error: Error?, in stretch: Int) {
        guard request != nil else { return }
        if let result {
            let words = ScriptText.words(in: result.bestTranscription.formattedString)
            if stretch == self.stretch { lastWordAt = Date() }
            if !words.isEmpty { onEvent(.heard(Heard(stretch: stretch, words: words))) }
        }
        guard stretch == self.stretch, error != nil || result?.isFinal == true else { return }
        failures = error == nil ? 0 : SessionPolicy.failures(after: failures, age: -startedAt.timeIntervalSinceNow)
        failures < SessionPolicy.failureLimit ? renew() : finish(.stopped)
    }
}
