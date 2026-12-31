import AVFoundation
import Speech

/// Uses the newest on-device recognizer this Mac has for the language.
struct AppleVoice: VoiceRecognizer {
    private enum Engine {
        /// macOS 26 and later, no time limit.
        case transcriber(Locale)
        case dictation(Locale)
    }

    func prepare(for locale: Locale) async throws {
        // Before asking for anything, so nobody grants access for nothing.
        guard await Self.engine(for: locale) != nil else { throw Self.missing(locale) }
        guard Self.canAsk("NSSpeechRecognitionUsageDescription") else { throw VoiceProblem.stopped }
        try await Self.askForMicrophone()
        guard await Self.speechAccess() else { throw VoiceProblem.speechDenied }
    }

    static func askForMicrophone() async throws {
        guard canAsk("NSMicrophoneUsageDescription") else { throw VoiceProblem.stopped }
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw VoiceProblem.microphoneDenied }
    }

    /// macOS ends an app that asks without a text for it.
    private static func canAsk(_ text: String) -> Bool { Bundle.main.object(forInfoDictionaryKey: text) != nil }

    func listen(in locale: Locale, hints: [String]) -> AsyncThrowingStream<VoiceEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    switch await Self.engine(for: locale) {
                    case .transcriber(let locale):
                        guard #available(macOS 26, *) else { throw VoiceProblem.stopped }
                        try await TranscriberListener.run(locale: locale, hints: hints) { continuation.yield($0) }
                    case .dictation(let locale):
                        try await DictationListener.run(locale: locale, hints: hints) { continuation.yield($0) }
                    case nil: throw Self.missing(locale)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func engine(for locale: Locale) async -> Engine? {
        if #available(macOS 26, *), let installed = await TranscriberListener.installedLocale(for: locale) { return .transcriber(installed) }
        // A region without its own model, such as English in Nepal, falls back to the usual one.
        let candidates = [locale, ScriptText.usual(for: locale.language.languageCode?.identifier ?? "en")]
        return candidates.first { SFSpeechRecognizer(locale: $0)?.supportsOnDeviceRecognition == true }.map(Engine.dictation)
    }

    private static func missing(_ locale: Locale) -> VoiceProblem {
        .languageMissing(locale.language.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) } ?? "This language")
    }

    private static func speechAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }
}
