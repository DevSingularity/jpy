import Foundation

/// Names of note files in a folder somebody chose.
enum NoteName {
    static let daily = "YYYY-MM-DD"

    /// A name that works on every disk and in the links of Obsidian.
    static func file(_ text: String) -> String {
        let scalars = visible(text).unicodeScalars.compactMap { scalar -> Character? in
            "/\\:|".unicodeScalars.contains(scalar) ? "-" : "*?\"<>#^[]".unicodeScalars.contains(scalar) ? nil : Character(scalar)
        }
        var name = String(String.UnicodeScalarView(scalars.flatMap(\.unicodeScalars)))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // A name may have 255 bytes. The rest is for a number, the ending and what iCloud adds.
        while name.utf8.count > 220 { name.removeLast() }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return name.isEmpty ? "Note" : name
    }

    /// Without what could hide or reorder a name on screen. Emoji keep the joiner that holds them together.
    static func visible(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .surrogate, .unassigned, .privateUse: scalar == "\t"
            case .format: scalar.value == 0x200D
            default: true
            }
        }))
    }

    /// The name of a day, written as in the settings of Obsidian: YYYY-MM-DD, or Daily/YYYY-MM-DD for a folder inside.
    /// Letters that spell no date stay as they are, so Daily is not the day and "aily". Brackets keep any letters.
    static func daily(_ format: String, on date: Date, locale: Locale = .current, zone: TimeZone = .current) -> String {
        func part(_ pattern: String, isWeek: Bool = false) -> String {
            let formatter = DateFormatter()
            formatter.calendar = Calendar(identifier: isWeek ? .iso8601 : .gregorian)
            (formatter.locale, formatter.timeZone, formatter.dateFormat) = (locale, zone, pattern)
            return formatter.string(from: date)
        }
        func ordinal() -> String {
            let formatter = NumberFormatter()
            (formatter.locale, formatter.numberStyle) = (locale, .ordinal)
            return formatter.string(from: NSNumber(value: Int(part("d")) ?? 0)) ?? part("d")
        }
        let format = format.trimmingCharacters(in: .whitespaces)
        let name = String((format.isEmpty ? daily : format).prefix(100)).replacing(#/\[([^\]]*)\]|[A-Za-z]+/#) { match -> String in
            if let literal = match.1 { return String(literal) }
            guard match.0.wholeMatch(of: #/(YYYY|GGGG|YY|MMMM|MMM|MM|M|Do|DD|D|dddd|ddd|WW|W)+/#) != nil else { return String(match.0) }
            return String(match.0).replacing(#/YYYY|GGGG|YY|MMMM|MMM|MM|M|Do|DD|D|dddd|ddd|WW|W/#) { token -> String in
                switch token.0 {
                case "GGGG": part("YYYY", isWeek: true)
                case "WW": part("ww", isWeek: true)
                case "W": part("w", isWeek: true)
                case "Do": ordinal()
                case "dddd": part("EEEE")
                case "ddd": part("EEE")
                default: part(String(token.0).replacing("Y", with: "y").replacing("D", with: "d"))
                }
            }
        }
        let parts = name.split(separator: "/").prefix(4).map { file(String($0)) }
        return parts.isEmpty ? daily(daily, on: date, locale: locale, zone: zone) : parts.joined(separator: "/")
    }
}
