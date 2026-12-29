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
        // A blank braille cell draws nothing but is not a space.
        if scalar.properties.isDefaultIgnorableCodePoint || scalar.value == 0x2800 { return true }
        return switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: false
        }
    }
}
