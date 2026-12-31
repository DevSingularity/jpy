import AppKit
import NaturalLanguage
import SwiftUI
import Translation

extension TranslationEngine {
    /// nil before macOS 15.
    static var system: TranslationEngine? {
        guard #available(macOS 15, *) else { return nil }
        return TranslationEngine(
            languages: { await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier) },
            status: { source, target in
                switch await LanguageAvailability().status(from: .init(identifier: source), to: .init(identifier: target)) {
                case .installed: .ready
                case .supported: .missing
                default: .unsupported
                }
            },
            guess: { text, identifiers in
                let recognizer = NLLanguageRecognizer()
                recognizer.languageConstraints = identifiers.map { NLLanguage($0) }
                recognizer.processString(text)
                return recognizer.languageHypotheses(withMaximum: 4).sorted { $0.value > $1.value }.map { ($0.key.rawValue, $0.value) }
            },
            knows: { text, language in
                let checker = NSSpellChecker.shared
                guard checker.availableLanguages.contains(language) else { return false }
                return checker.checkSpelling(of: text, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).length == 0
            },
            translate: translate)
    }

    @available(macOS 15, *)
    private static func translate(_ text: String, from source: String, to target: String) async throws -> String {
        let source = Locale.Language(identifier: source), target = Locale.Language(identifier: target)
        guard #available(macOS 26, *) else { return try await TranslationDesk.shared.translate(text, from: source, to: target) }
        let session = TranslationSession(installedSource: source, target: target)
        return try await withTaskCancellationHandler { try await session.translate(text).targetText } onCancel: { session.cancel() }
    }
}

/// Before macOS 26 only a view can translate, so a request waits here for one.
@available(macOS 15, *)
@MainActor @Observable
private final class TranslationDesk {
    static let shared = TranslationDesk()

    private(set) var configuration: TranslationSession.Configuration?
    @ObservationIgnored private var job: (id: UUID, text: String, answer: CheckedContinuation<String, any Error>)?
    @ObservationIgnored private var views = 0

    func translate(_ text: String, from source: Locale.Language, to target: Locale.Language) async throws -> String {
        guard views > 0 else { throw CancellationError() }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { answer in
                finish(job?.id, .failure(CancellationError()))
                job = (id, text, answer)
                if configuration?.source == source, configuration?.target == target { configuration?.invalidate() } else { configuration = .init(source: source, target: target) }
            }
        } onCancel: { Task { @MainActor in self.finish(id, .failure(CancellationError())) } }
    }

    func run(_ session: TranslationSession) async {
        guard let job else { return }
        do { finish(job.id, .success(try await session.translate(job.text).targetText)) } catch { finish(job.id, .failure(error)) }
    }

    private func finish(_ id: UUID?, _ result: Result<String, any Error>) {
        guard let job, job.id == id else { return }
        self.job = nil
        job.answer.resume(with: result)
    }

    func appeared() { views += 1 }

    /// Nobody is left to answer.
    func disappeared() {
        views -= 1
        if views == 0 { finish(job?.id, .failure(CancellationError())) }
    }
}

@available(macOS 15, *)
private struct TranslatingView: ViewModifier {
    func body(content: Content) -> some View {
        content.translationTask(TranslationDesk.shared.configuration) { await TranslationDesk.shared.run($0) }
            .onAppear(perform: TranslationDesk.shared.appeared)
            .onDisappear(perform: TranslationDesk.shared.disappeared)
    }
}

@available(macOS 15, *)
private struct LanguageDownload: ViewModifier {
    @Binding var pair: TranslationPair?

    func body(content: Content) -> some View {
        content.translationTask(pair.map { .init(source: .init(identifier: $0.source.id), target: .init(identifier: $0.written)) }) { session in
            // Closing the question is an answer too.
            try? await session.prepareTranslation()
            pair = nil
        }
    }
}

extension View {
    /// Goes on every view that shows a translation.
    @ViewBuilder
    func translates() -> some View {
        if #available(macOS 26, *) { self } else if #available(macOS 15, *) { modifier(TranslatingView()) } else { self }
    }

    /// macOS asks on the window of this view before it downloads a language. `pair` is nil again once that is over.
    @ViewBuilder
    func downloadsLanguages(_ pair: Binding<TranslationPair?>) -> some View {
        if #available(macOS 15, *) { modifier(LanguageDownload(pair: pair)) } else { self }
    }
}
