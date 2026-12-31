import SwiftUI

/// The lines people print for xbar and SwiftBar: titles, `---`, rows, and parameters after `|`.
/// Output never decides what is run, so a row that asks for a command is only text.
enum MenuLines {
    struct Line {
        /// What stands before the parameters. It may hold a `label | value` of its own.
        let text: String
        let parameters: [String: String]
        /// Nobody writes this by chance, so the output is meant for a menu.
        let isMark: Bool

        init(_ line: String) {
            guard let start = line.range(of: #"\|\s*[A-Za-z][A-Za-z0-9]*\s*="#, options: .regularExpression)?.lowerBound else {
                let bare = line.trimmingCharacters(in: .whitespaces)
                (text, parameters, isMark) = (bare.hasSuffix("|") ? String(bare.dropLast()) : line, [:], false)
                return
            }
            let read = MenuLines.parameters(line[line.index(after: start)...])
            (text, parameters) = (String(line[..<start]), read.values)
            isMark = read.isWhole && read.values.contains(where: MenuLines.isMark)
        }

        subscript(name: String) -> String? { parameters[name] }
        func says(_ name: String, _ answer: Bool) -> Bool { parameters[name]?.lowercased() == String(answer) }

        var dashes: Int? {
            let bare = text.trimmingCharacters(in: .whitespaces)
            return bare.count > 2 && bare.allSatisfy { $0 == "-" } ? bare.count : nil
        }

        var runsCommand: Bool { ["bash", "shell", "terminal"].contains { parameters[$0] != nil } }
        private var isOff: Bool { runsCommand || says("disabled", true) }
        var link: URL? { isOff ? nil : ScriptCard.link(parameters["href"], schemes: ["https", "http"]) }
        var refreshes: Bool { !isOff && says("refresh", true) }
        var symbol: String? { ScriptCard.symbol(parameters["sfimage"]) }
        var dye: UInt32? { parameters["color"].flatMap(MenuLines.dye) }
    }

    /// nil for everything that is not clearly this format.
    static func card(_ text: String, truncated: Bool) -> ScriptCard? {
        guard text.contains("|") || text.contains("---"), text.utf8.count <= ScriptCard.sizeLimit else { return nil }
        var lines = text.components(separatedBy: "\n").map(Line.init)
        let cut = lines.firstIndex { $0.dashes == 3 }
        // Files such as Markdown start with one, and there it means something else.
        guard (cut ?? 0) > 0 || lines.contains(where: \.isMark) else { return nil }
        // Its parameters may have lost their end.
        if truncated, lines.count > 1 { lines.removeLast() }

        var card = ScriptCard()
        var titles = lines[..<(cut ?? lines.count)]
        if let first = titles.firstIndex(where: { shown($0.text, of: $0, limit: 80) != nil }) {
            let title = titles.remove(at: first)
            card.value = shown(title.text, of: title, limit: 80)
            (card.symbol, card.link, card.refreshes, card.dye) = (title.symbol, title.link, title.refreshes, title.dye)
        }
        card.rows = titles.compactMap { row($0, isInMenu: false) }
        var startsGroup = true
        for line in lines.dropFirst(cut.map { $0 + 1 } ?? lines.count) {
            if line.dashes.map({ !$0.isMultiple(of: 2) }) == true { startsGroup = true }
            guard var row = row(line, isInMenu: true) else { continue }
            row.startsGroup = startsGroup && !card.rows.isEmpty
            startsGroup = false
            card.rows.append(row)
        }
        return card
    }

    private static func row(_ line: Line, isInMenu: Bool) -> ScriptCard.Row? {
        // One is for the menu bar only, the other for while Option is held.
        guard line.dashes == nil, !line.says("dropdown", false), !line.says("alternate", true) else { return nil }
        var text = Substring(line.text), level = 0
        while isInMenu, text.hasPrefix("--") { (text, level) = (text.dropFirst(2), level + 1) }
        let parts = ScriptOutput.Line(String(text))
        guard let full = UntrustedText.line(parts.label, limit: 120), let label = shown(parts.label, of: line, limit: 120) else { return nil }
        let spaces = line.says("trim", false) ? text.prefix { $0 == " " }.count : 0
        return ScriptCard.Row(label: label, value: parts.value.flatMap { UntrustedText.line($0, limit: 120) }, link: line.link, full: label == full ? nil : full,
                              symbol: line.symbol, dye: line.dye, indent: min(level * 3 + spaces, 9), refreshes: line.refreshes, runsCommand: line.runsCommand)
    }

    private static func shown(_ text: String, of line: Line, limit: Int) -> String? {
        guard let text = UntrustedText.line(text, limit: limit) else { return nil }
        guard let length = line["length"].flatMap(Int.init), length > 0, text.count > length else { return text }
        return text.prefix(length - 1) + "…"
    }

    /// `name=value`, with quotes around what holds blanks, and blanks or `|` between them.
    static func parameters(_ text: Substring) -> (values: [String: String], isWhole: Bool) {
        func isBlank(_ character: Character) -> Bool { character == " " || character == "\t" }
        var rest = text, values: [String: String] = [:], isWhole = true
        while true {
            rest = rest.drop { isBlank($0) || $0 == "|" }
            guard !rest.isEmpty else { return (values, isWhole) }
            guard let equals = rest.firstIndex(of: "=") else { return (values, false) }
            // A value with blanks and no quotes leaves words before the next name.
            let before = rest[..<equals], words = before.split(whereSeparator: isBlank), isSpaced = before.last.map(isBlank) == true
            if words.count != 1 { isWhole = false }
            rest = rest[rest.index(after: equals)...]
            // `a = b` is a value, `a= b=c` is an empty one.
            if isSpaced { rest = rest.drop(while: isBlank) }
            var value = ""
            if let quote = rest.first, quote == "\"" || quote == "'" {
                rest.removeFirst()
                while let next = rest.popFirst(), next != quote {
                    value.append(next)
                    if next == "\\", let escaped = rest.popFirst() { value.append(escaped) }
                }
            } else {
                value = String(rest.prefix { !isBlank($0) && $0 != "|" })
                rest = rest.dropFirst(value.count)
            }
            if let name = words.last { values[name.lowercased()] = value }
        }
    }

    /// Size, length, font and shell are words people print about other things, so alone they prove nothing.
    private static func isMark(_ name: String, _ value: String) -> Bool {
        switch name {
        case "href": URL(string: value)?.scheme != nil
        case "color", "sfcolor": dye(value) != nil || !value.isEmpty && value.allSatisfy(\.isLetter)
        case "refresh", "terminal", "trim", "dropdown", "alternate", "ansi", "emojize", "symbolize": ["true", "false"].contains(value.lowercased())
        case "bash", "param1", "sfimage": !value.isEmpty
        case "image", "templateimage": value.count > 60
        default: false
        }
    }

    // MARK: Colours

    /// The names scripts use, in jpy's own shades. An exact colour stays what it is.
    private static let names: [String: UInt32] = [
        "red": Hue.red.hex, "darkred": Hue.red.hex, "indianred": Hue.red.hex, "tomato": Hue.red.hex, "orange": Hue.orange.hex, "yellow": Hue.yellow.hex, "gold": Hue.yellow.hex,
        "green": Hue.green.hex, "darkgreen": Hue.green.hex, "lightgreen": Hue.green.hex, "limegreen": Hue.green.hex, "lime": Hue.green.hex,
        "cyan": Hue.cyan.hex, "teal": Hue.cyan.hex, "blue": Hue.blue.hex, "royalblue": Hue.blue.hex, "purple": Hue.violet.hex, "violet": Hue.violet.hex,
        "pink": 0xFFC0CB, "hotpink": 0xFF69B4, "magenta": 0xFF00FF, "brown": 0xA52A2A, "black": 0x000000, "gray": 0x808080, "grey": 0x808080, "lightgray": 0xD3D3D3, "lightgrey": 0xD3D3D3, "white": 0xFFFFFF,
    ]

    /// Of two colours the second is for a dark menu bar. How see-through one is does not count.
    static func dye(_ text: String) -> UInt32? {
        guard let text = text.lowercased().split(separator: ",").last.map({ $0.trimmingCharacters(in: .whitespaces) }) else { return nil }
        if let known = names[text] { return known }
        var digits = text.dropFirst()[...]
        guard text.first == "#", [3, 4, 6, 8].contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        digits = digits.prefix(digits.count < 6 ? 3 : 6)
        return UInt32(digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : String(digits), radix: 16)
    }
}

/// A colour a script asked for, made readable. Where people chose one colour for everything, it is not used.
struct ScriptDye: ShapeStyle, Hashable {
    let hex: UInt32
    let otherwise: Color

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        guard environment.palette.source == .own else { return otherwise.resolve(in: environment) }
        return Color(hex: hex).resolve(in: environment).readable(on: environment.surface)
    }
}
