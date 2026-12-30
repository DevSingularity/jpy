import Foundation

struct Snippet: Codable, Identifiable, Equatable {
    enum Placeholder: String, CaseIterable, Identifiable {
        case date, time, clipboard
        var id: String { rawValue }
        var token: String { "{\(rawValue)}" }
    }

    var id = UUID()
    var name = ""
    /// Typing exactly this puts the snippet first.
    var keyword = ""
    var text = ""
    /// Set for text that was copied, where "{date}" is part of what was copied. nil fills in the placeholders.
    var keepsPlaceholders: Bool?

    static func hasPlaceholder(_ text: String) -> Bool { Placeholder.allCases.contains { text.contains($0.token) } }

    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !text.isEmpty }

    /// One pass, so a copied "{date}" stays as it was copied. `clipboard` is read only when it is used.
    func expanded(at date: Date = Date(), locale: Locale = .current, zone: TimeZone = .current, clipboard: () -> String?) -> String {
        if keepsPlaceholders == true { return text }
        var result = "", rest = text[...]
        while let open = rest.firstIndex(of: "{") {
            result += rest[..<open]
            rest = rest[open...]
            guard let placeholder = Placeholder.allCases.first(where: { rest.hasPrefix($0.token) }) else {
                result.append(rest.removeFirst())
                continue
            }
            rest = rest.dropFirst(placeholder.token.count)
            switch placeholder {
            case .date: result += date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale, timeZone: zone))
            case .time: result += date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: zone))
            case .clipboard: result += clipboard() ?? ""
            }
        }
        return result + rest
    }
}
