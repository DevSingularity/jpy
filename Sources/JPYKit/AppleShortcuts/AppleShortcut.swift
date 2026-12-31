import Foundation

/// One from the Shortcuts app of macOS. Not to be confused with keys that do something.
struct AppleShortcut: Codable, Hashable, Identifiable, Sendable {
    /// Stays the same when somebody renames it.
    let id: String
    var name: String

    static let symbol = "square.2.layers.3d.fill"
    static let app = "/System/Applications/Shortcuts.app"
    static let nameLimit = 60
    /// More than fits beside the camera is not a short answer.
    static let answerLimit = 40

    static let demo = ["Resize for the web", "Start work", "Log a glass of water", "Text Maya that I am late"].enumerated().map { AppleShortcut(id: "00000000-0000-4000-8000-00000000000\($0)", name: $1) }

    static func isID(_ text: String) -> Bool { UUID(uuidString: text) != nil }

    /// What `shortcuts list --show-identifiers` prints: a name and its identifier in brackets on each line.
    static func list(_ text: String) -> [AppleShortcut] {
        var known = Set<String>()
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            guard let match = line.wholeMatch(of: #/(.+) \(([0-9A-Fa-f-]{36})\)/#), isID(String(match.2)), known.insert(String(match.2)).inserted else { return nil }
            return AppleShortcut(id: String(match.2), name: UntrustedText.line(String(match.1), limit: nameLimit) ?? "Shortcut")
        }
    }

    /// What it handed back, when that is one short line. nil for pictures, files and long texts.
    static func answer(_ data: Data) -> String? {
        guard data.count <= 1000, let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.contains(where: \.isNewline),
              let line = UntrustedText.line(text, limit: answerLimit + 1), line.count <= answerLimit else { return nil }
        return line
    }
}
