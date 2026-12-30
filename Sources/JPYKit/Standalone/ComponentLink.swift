import Foundation

/// `jpy://open/clocks`. Any web page can offer a link, so one can only show a component.
extension ActivityID {
    /// nil for Script: showing it runs the person's own command.
    var link: URL? { self == .script ? nil : URL(string: "jpy://open/\(rawValue)") }

    /// Only the exact links above. Nothing is decoded, trimmed or guessed.
    init?(link: URL) {
        guard let match = Self.allCases.first(where: { $0.link?.absoluteString == link.absoluteString }) else { return nil }
        self = match
    }
}
