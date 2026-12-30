import Foundation

/// Something to type before a link, a snippet or a script can run.
struct Blank: Equatable, Identifiable {
    /// What fills it is kept under this.
    let id: String
    var title: String
    /// Used when nothing is typed. nil makes it required.
    var usual: String?
    var choices: [String] = []
    var isSecret = false
}

/// Text with parts that are filled in when it is used, written as Raycast writes them, so what people bring along keeps working.
/// Described at manual.raycast.com/dynamic-placeholders.
struct Template: Equatable {
    enum Kind: String, CaseIterable { case date, time, datetime, day, clipboard, cursor, uuid, argument, query }
    enum Change: String { case uppercase, lowercase, trim, percentEncode = "percent-encode", jsonString = "json-stringify", raw }
    enum Place { case snippet, link, path }

    fileprivate struct Filled: Equatable {
        var kind: Kind
        var options: [String: String]
        var changes: [Change]
        var blank: Blank?
    }

    fileprivate enum Part: Equatable { case text(String), filled(Filled) }

    /// Where the values come from. `clipboard` is asked only when it is used, 0 being the newest copy.
    struct Source {
        var date = Date()
        var locale = Locale.current
        var zone = TimeZone.current
        var clipboard: (Int) -> String? = { _ in nil }
    }

    fileprivate let parts: [Part]
    /// Each once, in the order they stand in the text.
    let blanks: [Blank]
    let place: Place

    /// Whatever does not read as one of the known parts stays text.
    init(_ text: String, for place: Place) {
        var parts: [Part] = [], blanks: [Blank] = [], plain = "", rest = text[...]
        while let open = rest.firstIndex(of: "{") {
            plain += rest[..<open]
            rest = rest[open...]
            guard let match = rest.prefixMatch(of: Self.pattern), var part = Filled(match.1, options: match.2, changes: match.3, in: place) else {
                plain.append(rest.removeFirst())
                continue
            }
            if part.kind == .argument || part.kind == .query {
                let blank = Blank(part, number: blanks.count + 1)
                part.blank = blank
                if !blanks.contains(where: { $0.id == blank.id }) { blanks.append(blank) }
            }
            if !plain.isEmpty { parts.append(.text(plain)) }
            plain = ""
            parts.append(.filled(part))
            rest = rest[match.range.upperBound...]
        }
        plain += rest
        if !plain.isEmpty { parts.append(.text(plain)) }
        (self.parts, self.blanks, self.place) = (parts, blanks, place)
    }

    var isPlain: Bool { parts.allSatisfy { if case .text = $0 { true } else { false } } }

    var usesClipboard: Bool { parts.contains { if case .filled(let part) = $0 { part.kind == .clipboard } else { false } } }

    /// One pass, so a copied "{date}" stays as it was copied. `values` are by the identifier of the blank.
    /// `stepsBack` is how many characters stand after the place for the caret.
    func filled(_ values: [String: String] = [:], from source: Source) -> (text: String, stepsBack: Int) {
        var result = "", caret: String.Index?
        for part in parts {
            switch part {
            case .text(let text): result += text
            case .filled(let part) where part.kind == .cursor: caret = caret ?? result.endIndex
            case .filled(let part): result += part.value(values, source, place)
            }
        }
        return (result, caret.map { result.distance(from: $0, to: result.endIndex) } ?? 0)
    }

    /// Editors turn straight quotes into curly ones. Kept, because Search reads its links on every key and building this costs more than using it.
    private static let pattern = #/\{(\w+)((?:\s+\w+\s*=\s*(?:["“”][^"“”]*["“”]|[^\s}|"“”]+))*)((?:\s*\|\s*[\w-]+)*)\s*\}/#
}

private extension Template.Filled {
    private static let option = #/(\w+)\s*=\s*(?:["“”]([^"“”]*)["“”]|([^\s}|"“”]+))/#

    /// nil when Raycast would not fill it in either.
    init?(_ name: Substring, options text: Substring, changes list: Substring, in place: Template.Place) {
        guard let kind = Template.Kind(rawValue: String(name)), kind != (place == .snippet ? .query : .cursor) else { return nil }
        var options: [String: String] = [:]
        for option in text.matches(of: Self.option) { options[String(option.1)] = String(option.2 ?? option.3 ?? "") }
        let names = list.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }, changes = names.compactMap(Template.Change.init)
        let allowed: Set<String> = switch kind {
        case .date, .time, .datetime, .day: ["offset", "format", "locale"]
        case .clipboard: ["offset"]
        case .argument: ["name", "default", "options"]
        case .cursor, .uuid, .query: []
        }
        guard changes.count == names.count, allowed.isSuperset(of: options.keys) else { return nil }
        if let offset = options["offset"] {
            guard kind == .clipboard ? Int(offset).map((0...999).contains) == true : Self.offset(offset) != nil else { return nil }
        }
        self.init(kind: kind, options: options, changes: changes)
    }

    /// "+2d -3h" in calendar units.
    static func offset(_ text: String) -> [(unit: Calendar.Component, amount: Int)]? {
        let units: [Character: Calendar.Component] = ["m": .minute, "h": .hour, "d": .day, "M": .month, "y": .year]
        let parts = text.split(separator: " ").map { part -> (Calendar.Component, Int)? in
            guard let sign = part.first, "+-".contains(sign), let unit = part.last.flatMap({ units[$0] }), let amount = Int(part.dropFirst().dropLast()), (0...100_000).contains(amount) else { return nil }
            return (unit, sign == "-" ? -amount : amount)
        }
        return parts.isEmpty || parts.contains { $0 == nil } ? nil : parts.compactMap { $0 }
    }

    func value(_ values: [String: String], _ source: Template.Source, _ place: Template.Place) -> String {
        let text = switch kind {
        case .clipboard: source.clipboard(options["offset"].flatMap(Int.init) ?? 0) ?? ""
        case .uuid: UUID().uuidString
        case .argument, .query: blank.map { blank in values[blank.id].flatMap { $0.isEmpty ? nil : $0 } ?? blank.usual ?? "" } ?? ""
        case .date, .time, .datetime, .day: date(source)
        case .cursor: ""
        }
        // A web address stays an address, whatever is typed.
        return (changes + (place == .link && !changes.contains(.raw) && !changes.contains(.percentEncode) ? [.percentEncode] : [])).reduce(text) { text, change in
            switch change {
            case .uppercase: text.uppercased()
            case .lowercase: text.lowercased()
            case .trim: text.trimmingCharacters(in: .whitespacesAndNewlines)
            case .percentEncode: text.addingPercentEncoding(withAllowedCharacters: Self.safe) ?? ""
            case .jsonString: (try? JSONEncoder().encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? text
            case .raw: text
            }
        }
    }

    private static let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private func date(_ source: Template.Source) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = source.zone
        let date = (options["offset"].flatMap(Self.offset) ?? []).reduce(source.date) { calendar.date(byAdding: $1.unit, value: $1.amount, to: $0) ?? $0 }
        let locale = options["locale"].map(Locale.init(identifier:)) ?? source.locale
        if let format = options["format"] {
            let formatter = DateFormatter()
            (formatter.locale, formatter.timeZone, formatter.dateFormat) = (locale, source.zone, format)
            return formatter.string(from: date)
        }
        func style(_ day: Date.FormatStyle.DateStyle, _ time: Date.FormatStyle.TimeStyle) -> Date.FormatStyle { .init(date: day, time: time, locale: locale, timeZone: source.zone) }
        return switch kind {
        case .time: date.formatted(style(.omitted, .shortened))
        case .datetime: "\(date.formatted(style(.long, .omitted))) \(date.formatted(style(.omitted, .shortened)))"
        case .day: date.formatted(Date.FormatStyle(locale: locale, timeZone: source.zone).weekday(.wide))
        default: date.formatted(style(.long, .omitted))
        }
    }
}

private extension Blank {
    /// The same name twice is one blank. Without a name each stands alone.
    init(_ part: Template.Filled, number: Int) {
        let name = part.kind == .query ? "query" : part.options["name"] ?? ""
        id = name.isEmpty ? "blank \(number)" : name
        title = part.kind == .query ? "What to look for" : name.isEmpty ? "Blank \(number)" : name.prefix(1).uppercased() + name.dropFirst()
        usual = part.options["default"]
        choices = (part.options["options"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
