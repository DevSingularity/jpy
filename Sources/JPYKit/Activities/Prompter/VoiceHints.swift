import Foundation

/// Unusual words of a script, so names and jargon are heard correctly.
enum VoiceHints {
    static let limit = 100

    static func words(from words: [String]) -> [String] {
        var seen: Set<String> = []
        let plain = words.map { $0.trimmingCharacters(in: .alphanumerics.inverted) }.filter { $0.count >= 5 && seen.insert($0.lowercased()).inserted }
        // Capitals inside a sentence are names more often than not.
        return Array((plain.filter { $0.first?.isUppercase == true } + plain.filter { $0.first?.isUppercase != true }).prefix(limit))
    }
}
