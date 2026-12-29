import SwiftUI

/// Text from outside jpy. Anything that could hide, reorder or fake what is shown becomes a visible escape.
struct UntrustedText: Equatable {
    struct Piece: Equatable {
        var text: String
        var isEscape: Bool
    }

    let pieces: [Piece]

    init(_ raw: String) {
        var pieces: [Piece] = []
        var marks = 0
        for scalar in raw.unicodeScalars {
            marks = Self.isMark(scalar) ? marks + 1 : 0
            let isEscape = marks > 2 || Self.hides(scalar)
            let text = isEscape ? Self.escape(scalar) : String(scalar)
            if let last = pieces.indices.last, pieces[last].isEscape == isEscape {
                pieces[last].text.unicodeScalars.append(contentsOf: text.unicodeScalars)
            } else {
                pieces.append(Piece(text: text, isEscape: isEscape))
            }
        }
        self.pieces = pieces
    }

    var string: String { pieces.map(\.text).joined() }
    var hasEscapes: Bool { pieces.contains(where: \.isEscape) }

    /// Reads strictly left to right, so the order on screen is the order that runs.
    var attributed: AttributedString {
        var result = AttributedString()
        let isMixed = pieces.contains { $0.text.unicodeScalars.contains(where: Self.isRightToLeft) }
        for piece in pieces {
            let text = isMixed ? piece.text.replacingOccurrences(of: "\n", with: "\u{202C}\n\u{202D}") : piece.text
            var part = AttributedString(text)
            if piece.isEscape { part.foregroundColor = Theme.orange }
            result += part
        }
        return isMixed ? AttributedString("\u{202D}") + result + AttributedString("\u{202C}") : result
    }

    /// One short line for a project or tool name.
    static func name(_ raw: String, limit: Int = 60) -> String {
        let line = Self(String(raw.prefix(400))).string.replacingOccurrences(of: "\n", with: "\\n").trimmingCharacters(in: .whitespaces)
        guard line.count > limit else { return line }
        let head = (limit - 1) / 2
        return "\(line.prefix(limit - 1 - head))…\(line.suffix(head))"
    }

    private static func hides(_ scalar: Unicode.Scalar) -> Bool {
        if scalar == "\n" || scalar == " " { return false }
        // A blank braille cell draws nothing but is not a space.
        if scalar.properties.isDefaultIgnorableCodePoint || scalar.value == 0x2800 { return true }
        return switch scalar.properties.generalCategory {
        case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator, .spaceSeparator: true
        default: false
        }
    }

    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        [.nonspacingMark, .enclosingMark].contains(scalar.properties.generalCategory)
    }

    private static func isRightToLeft(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x590...0x8FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: true
        default: false
        }
    }

    private static func escape(_ scalar: Unicode.Scalar) -> String {
        switch scalar {
        case "\t": "\\t"
        case "\r": "\\r"
        default: "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
        }
    }
}
