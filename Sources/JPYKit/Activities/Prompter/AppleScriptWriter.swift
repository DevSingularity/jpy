import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's on-device model. Unavailable before macOS 26 and wherever Apple Intelligence is off.
struct AppleScriptWriter: ScriptWriter {
    enum Failure: LocalizedError {
        case unavailable, tooLong, declined, language, noText
        var errorDescription: String? {
            switch self {
            case .unavailable: "Apple Intelligence is not ready right now."
            case .tooLong: "This part of the script is too long."
            case .declined: "Apple's model declined to work on this text."
            case .language: "Apple's model does not know this language."
            case .noText: "Nothing came back."
            }
        }
    }

    var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(macOS 26, *) { return SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    func rewrite(_ text: String, following instructions: String) async throws -> String {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { throw Failure.unavailable }
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        do {
            let session = LanguageModelSession(model: model, instructions: instructions)
            let result = try await session.respond(to: text, options: GenerationOptions(temperature: 0.4)).content
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !result.isEmpty else { throw Failure.noText }
            return result
        } catch let error as LanguageModelSession.GenerationError {
            throw switch error {
            case .exceededContextWindowSize: Failure.tooLong
            case .guardrailViolation, .refusal: Failure.declined
            case .unsupportedLanguageOrLocale: Failure.language
            default: Failure.unavailable
            }
        }
        #else
        throw Failure.unavailable
        #endif
    }
}
