import Foundation

/// How fast a script has to be read to end on time.
enum Pace {
    static let speeds = 60.0...300
    static let step = 10.0
    /// Above this most people trip over their words.
    static let comfortable = 190.0
    static let lengths = 5...(3 * 3600)

    static func speed(words: Int, seconds: Int) -> Double { seconds > 0 ? Double(words) * 60 / Double(seconds) : 0 }

    static func seconds(words: Int, speed: Double) -> Int { speed > 0 ? Int((Double(words) * 60 / speed).rounded(.up)) : 0 }

    /// Words to cut before the target can be said comfortably.
    static func surplus(words: Int, seconds: Int) -> Int { max(0, words - Int(Double(seconds) * comfortable / 60)) }

    /// Reads "2:30", "1:04:00", "90s" and "3", which means minutes.
    static func parse(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespaces).lowercased()
        let seconds: Double?
        if text.contains(":") {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
            guard (2...3).contains(parts.count), parts.allSatisfy({ $0 != nil }), parts.dropFirst().allSatisfy({ (0..<60).contains($0!) }) else { return nil }
            seconds = Double(parts.reduce(0) { $0 * 60 + $1! })
        } else if text.hasSuffix("s") {
            seconds = Double(text.dropLast().trimmingCharacters(in: .whitespaces))
        } else {
            seconds = Double(text.replacing(",", with: ".").replacing(#/\s*m(in)?$/#, with: "")).map { $0 * 60 }
        }
        guard let seconds, seconds.isFinite, seconds >= Double(lengths.lowerBound), seconds <= Double(lengths.upperBound) else { return nil }
        return Int(seconds.rounded())
    }
}
