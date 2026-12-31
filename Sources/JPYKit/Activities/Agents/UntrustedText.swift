import Foundation

/// Text from outside jpy. Anything that could hide, reorder or fake what is shown becomes a visible escape.
enum UntrustedText {
    /// One short line for a project name.
    static func name(_ raw: String, limit: Int = 60) -> String {
        let line = visible(String(raw.unicodeScalars.prefix(400))).trimmingCharacters(in: .whitespaces)
        guard line.count > limit else { return line }
        let tail = (limit - 1) / 2
        return "\(line.prefix(limit - 1 - tail))…\(line.suffix(tail))"
    }

    /// One readable line, with emoji as they are. nil when there is nothing to see in it.
    static func line(_ raw: String, limit: Int) -> String? {
        let plain = String(String.UnicodeScalarView(raw.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint || $0 == "\u{200D}" || $0 == "\u{FE0F}" }
            .map { $0.properties.generalCategory == .control || $0.properties.isWhitespace ? " " : $0 }))
        // One character can hold any number of accents. The longest emoji have 14 parts.
        let short = plain.split(separator: " ").joined(separator: " ").prefix(limit).map { String(String.UnicodeScalarView($0.unicodeScalars.prefix(16))) }
        let line = short.joined().trimmingCharacters(in: .whitespaces)
        let isVisible = line.unicodeScalars.contains { !$0.properties.isDefaultIgnorableCodePoint && ![.nonspacingMark, .enclosingMark].contains($0.properties.generalCategory) }
        return isVisible ? line : nil
    }

    private static func visible(_ raw: String) -> String {
        var marks = 0
        return raw.unicodeScalars.reduce(into: "") { result, scalar in
            let isMark = [.nonspacingMark, .enclosingMark].contains(scalar.properties.generalCategory)
            marks = isMark ? marks + 1 : 0
            let text = marks > 2 || hides(scalar) ? "\\u{\(String(scalar.value, radix: 16, uppercase: true))}" : String(scalar)
            result.unicodeScalars.append(contentsOf: text.unicodeScalars)
        }
    }

    private static func hides(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == " " { return false }
        // A blank braille cell and the mark for an attachment draw nothing but are not spaces.
        if scalar.properties.isDefaultIgnorableCodePoint || [0x2800, 0xFFFC].contains(scalar.value) { return true }
        return switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: false
        }
    }
}
