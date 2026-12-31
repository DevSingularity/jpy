import Foundation

enum VoiceEvent: Equatable, Sendable {
    /// The microphone is on and words will follow.
    case ready
    case heard(Heard)
}

enum VoiceProblem: Error, Equatable {
    case languageMissing(String)
    case microphoneDenied, speechDenied
    case noMicrophone
    case stopped

    var title: String {
        switch self {
        case .languageMissing(let language): "\(language) is not on this Mac"
        case .microphoneDenied: "The microphone is off for jpy"
        case .speechDenied: "Speech recognition is off for jpy"
        case .noMicrophone: "No microphone found"
        case .stopped: "Voice stopped working"
        }
    }

    var message: String {
        switch self {
        case .languageMissing: "Add it under Dictation in Keyboard settings, or let the text move while you speak."
        case .microphoneDenied: "Allow it in System Settings, or scroll at a steady speed."
        case .speechDenied: "Allow it in System Settings, or let the text move while you speak."
        case .noMicrophone: "Connect one, or scroll at a steady speed."
        case .stopped: "Try again, or scroll at a steady speed."
        }
    }

    /// What still works. Hearing that somebody talks needs no words.
    var instead: PrompterOptions.Scrolling {
        switch self {
        case .languageMissing, .speechDenied: .speaking
        case .microphoneDenied, .noMicrophone, .stopped: .steady
        }
    }

    var settingsURL: URL? {
        switch self {
        case .languageMissing: URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
        case .microphoneDenied: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .speechDenied: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        case .noMicrophone, .stopped: nil
        }
    }
}

/// Turns speech into words on this Mac. Audio never leaves it.
protocol VoiceRecognizer: Sendable {
    /// Checks the language, then asks for access if nobody has yet. Throws a `VoiceProblem`.
    func prepare(for locale: Locale) async throws
    /// Listens until the task reading the stream ends. `hints` are unusual words to expect.
    func listen(in locale: Locale, hints: [String]) -> AsyncThrowingStream<VoiceEvent, Error>
}

/// When to start a fresh request, since one recognition request cannot run forever.
enum SessionPolicy {
    static let softLimit: TimeInterval = 40
    static let hardLimit: TimeInterval = 55
    /// Long enough to be between sentences.
    static let quiet: TimeInterval = 0.7
    static let failureLimit = 5

    static func shouldRenew(age: TimeInterval, sinceLastWord: TimeInterval) -> Bool {
        age >= hardLimit || age >= softLimit && sinceLastWord >= quiet
    }

    /// Counts failures in a row. A request that ran for a while and then ended is normal.
    static func failures(after previous: Int, age: TimeInterval) -> Int { age < 1 ? previous + 1 : 0 }
}
