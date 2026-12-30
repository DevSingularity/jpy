import Foundation

/// Another way to paste a copy, worked out on this Mac.
enum ClipboardForm: CaseIterable, Equatable {
    case hex, rgb, hsl, swiftUI
    case cleanLink, markdownLink, site
    case fileNames, filePaths, terminalPaths
    case oneLine, list, capitals, small, titled, laidOutJSON, shortJSON

    var title: String {
        switch self {
        case .hex: "Hex"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .swiftUI: "SwiftUI"
        case .cleanLink: "Without tracking"
        case .markdownLink: "Markdown link"
        case .site: "Only the site"
        case .fileNames: "Names"
        case .filePaths: "Paths"
        case .terminalPaths: "Paths for Terminal"
        case .oneLine: "On one line"
        case .list: "As a list"
        case .capitals: "All capitals"
        case .small: "Small letters"
        case .titled: "Title case"
        case .laidOutJSON: "JSON laid out"
        case .shortJSON: "JSON on one line"
        }
    }

    /// The ones that say something else than the copy itself.
    static func all(for item: ClipboardItem) -> [(form: ClipboardForm, text: String)] {
        let text = source(item)
        return allCases.compactMap { form in form.applied(to: text, of: item).flatMap { $0 == text || $0.isEmpty ? nil : (form, $0) } }
    }

    /// What a form starts from. Pictures give the words in them.
    static func source(_ item: ClipboardItem) -> String {
        switch item.kind {
        case .image: item.found ?? ""
        case .file: item.files.joined(separator: "\n")
        case .text, .link, .color: item.text
        }
    }

    func applied(to text: String, of item: ClipboardItem) -> String? {
        switch self {
        case .hex, .rgb, .hsl, .swiftUI: item.kind == .color ? color(ClipboardColor(text)) : nil
        case .cleanLink: item.kind == .link ? Self.withoutTracking(text) : nil
        case .markdownLink: item.kind == .link ? URL(string: text)?.host().map { "[\(item.name ?? Self.short($0))](\(text))" } : nil
        case .site: item.kind == .link ? URL(string: text)?.host().map(Self.short) : nil
        case .fileNames: item.kind == .file ? item.files.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n") : nil
        case .filePaths: item.kind == .file ? item.files.map { ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n") : nil
        case .terminalPaths: item.kind == .file ? item.files.map(Self.quoted).joined(separator: " ") : nil
        case .oneLine: isWords(item) && text.contains(where: \.isNewline) ? text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ") : nil
        case .list: isWords(item) && text.contains(where: \.isNewline) ? ClipboardJoin.list.joined(Self.lines(text)) : nil
        case .capitals: isWords(item) ? text.uppercased() : nil
        case .small: isWords(item) ? text.lowercased() : nil
        case .titled: isWords(item) && !text.contains(where: \.isNewline) ? text.capitalized : nil
        case .laidOutJSON: isWords(item) ? Self.json(text, laidOut: true) : nil
        case .shortJSON: isWords(item) ? Self.json(text, laidOut: false) : nil
        }
    }

    private func isWords(_ item: ClipboardItem) -> Bool { item.kind == .text || item.kind == .image }

    private func color(_ color: ClipboardColor?) -> String? {
        guard let color else { return nil }
        let opaque = PickedColor(red: color.red, green: color.green, blue: color.blue)
        return switch self {
        case .rgb: opaque.text(in: .rgb)
        case .hsl: opaque.text(in: .hsl)
        case .swiftUI: opaque.text(in: .swiftUI)
        default: color.hex
        }
    }

    static func lines(_ text: String) -> [String] { text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }

    private static func short(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }

    private static func quoted(_ path: String) -> String { "'" + path.replacing("'", with: "'\\''") + "'" }

    /// Only names that nothing but tracking uses. Whatever else stands in the address is there for a reason.
    private static let tracking: Set<String> = ["fbclid", "gclid", "gbraid", "wbraid", "dclid", "msclkid", "yclid", "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "vero_id", "oly_anon_id", "oly_enc_id", "ttclid", "twclid"]

    private static func withoutTracking(_ text: String) -> String? {
        guard var parts = URLComponents(string: text), let items = parts.percentEncodedQueryItems else { return nil }
        let kept = items.filter { !tracking.contains($0.name.lowercased()) && !$0.name.lowercased().hasPrefix("utm_") }
        guard kept.count < items.count else { return nil }
        parts.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return parts.string
    }

    /// Only the space between things changes. Reading and writing it again would lose the order of the keys and the end of long numbers.
    private static func json(_ text: String, laidOut: Bool) -> String? {
        guard let first = text.first(where: { !$0.isWhitespace }), "{[".contains(first), (try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil else { return nil }
        var result = "", depth = 0, isQuoted = false, isEscaped = false, opened = false
        func line() { if laidOut { result += "\n" + String(repeating: "  ", count: depth) } }
        for letter in text {
            if isQuoted {
                result.append(letter)
                isQuoted = isEscaped || letter != "\""
                isEscaped = !isEscaped && letter == "\\"
                continue
            }
            if letter.isWhitespace { continue }
            let closes = letter == "}" || letter == "]"
            if closes {
                depth -= 1
                if !opened { line() }
            } else if opened { line() }
            opened = letter == "{" || letter == "["
            result.append(letter)
            switch letter {
            case "{", "[": depth += 1
            case ",": line()
            case ":": if laidOut { result += " " }
            case "\"": isQuoted = true
            default: break
            }
        }
        return result
    }
}

/// How several copies become one text. Return puts one on each line.
enum ClipboardJoin: CaseIterable, Equatable {
    case commas, spaces, emptyLines, list, numbers

    var title: String {
        switch self {
        case .commas: "With commas"
        case .spaces: "With spaces"
        case .emptyLines: "With empty lines"
        case .list: "As a list"
        case .numbers: "As a numbered list"
        }
    }

    func joined(_ texts: [String]) -> String {
        switch self {
        case .commas: texts.joined(separator: ", ")
        case .spaces: texts.joined(separator: " ")
        case .emptyLines: texts.joined(separator: "\n\n")
        case .list: texts.map { "- \($0)" }.joined(separator: "\n")
        case .numbers: texts.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n")
        }
    }
}
