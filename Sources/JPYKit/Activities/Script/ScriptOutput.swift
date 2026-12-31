import Foundation

struct ScriptOutput: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case exited(Int32), timedOut, failedToStart

        var succeeded: Bool { self == .exited(0) }

        var title: String {
            switch self {
            case .exited(0): "Ready"
            case .exited(let code): "Exit \(code)"
            case .timedOut: "Timed out"
            case .failedToStart: "Could not start"
            }
        }

        var compactTitle: String {
            switch self {
            case .timedOut: "Timeout"
            case .failedToStart: "Failed"
            case .exited: title
            }
        }
    }

    struct Line: Equatable {
        let label: String
        var value: String?

        init(_ line: String) {
            if let bar = line.firstIndex(of: "|") {
                let left = line[..<bar].trimmingCharacters(in: .whitespaces)
                let right = line[line.index(after: bar)...].trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty {
                    label = left
                    value = right
                    return
                }
            }
            label = line
        }
    }

    let text: String
    let status: Status
    let truncated: Bool
    /// nil for plain text, and for JSON that is no card.
    let card: ScriptCard?
    /// The card was made from lines for xbar or SwiftBar. It never needs anybody.
    let isMenu: Bool

    init(text: String, status: Status, truncated: Bool = false) {
        var clean = text
            .replacingOccurrences(of: #"\x1B\[[0-?]*[ -/]*[@-~]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^\P{Cc}\t\r\n]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        while clean.last?.isNewline == true { clean.removeLast() }
        self.text = clean
        self.status = status
        self.truncated = truncated
        let own = ScriptCard(clean)
        var menu = own == nil ? MenuLines.card(clean, truncated: truncated) : nil
        // A menu bar often starts with a count, such as 5 mails, which is no share of anything.
        if let title = menu?.value { menu?.gauge = Self.gauge(title, needsPercent: true) }
        (card, isMenu) = (own ?? menu, menu != nil)
    }

    /// Plain text becomes a card too: the first line is its big fact, the others are its rows.
    var shown: ScriptCard {
        card ?? ScriptCard(value: hero.isEmpty ? nil : hero, gauge: gauge, rows: details.map { .init(label: $0.label, value: $0.value) })
    }

    var hero: String { String(text.prefix { !$0.isNewline }) }

    var details: [Line] {
        text.components(separatedBy: "\n").dropFirst().map(Line.init)
    }

    var gauge: Double? { Self.gauge(hero) }

    private static func gauge(_ hero: String, needsPercent: Bool = false) -> Double? {
        guard let range = hero.range(of: #"^\s*[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?=\#(needsPercent ? #"\s?%"# : #"$|[\s%]"#))"#, options: .regularExpression),
              let number = Double(hero[range].trimmingCharacters(in: .whitespaces)), number.isFinite else { return nil }
        return min(max(number / 100, 0), 1)
    }

    var firstLink: URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .first { ($0.scheme == "https" || $0.scheme == "http") && $0.host != nil }
    }

    /// Links of a card are checked more strictly than those found in text.
    var anyLink: URL? { card == nil ? firstLink : card?.rows.lazy.compactMap(\.link).first }

    var hasContent: Bool { card?.hasContent ?? !text.isEmpty }

    static let demo = ScriptOutput(text: #"{"card":1,"closed":"68%","value":"68% used","gauge":0.68,"rows":[{"label":"Available","value":"152 GB"},{"label":"Volume","value":"Macintosh HD"}]}"#, status: .exited(0))
}
