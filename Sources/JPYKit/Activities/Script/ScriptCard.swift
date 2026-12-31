import AppKit

/// What a command or another program wants shown. Each field is checked by itself, so a wrong one only loses itself.
/// The format is in docs/COMPONENTS.md and has to stay as it is, because people write scripts for it.
struct ScriptCard: Equatable, Sendable {
    struct Row: Equatable, Sendable {
        let label: String
        var value: String?
        var link: URL?

        // Only from `MenuLines`.
        /// The label before it was made shorter.
        var full: String?
        var symbol: String?
        var dye: UInt32?
        /// In steps of 4 points.
        var indent = 0
        var startsGroup = false
        var refreshes = false
        /// It asks for a command, which jpy does not run.
        var runsCommand = false

        var acts: Bool { link != nil || refreshes }
    }

    static let sizeLimit = 16_384

    var closed: String?
    var symbol: String?
    var title: String?
    var value: String?
    var gauge: Double?
    var rows: [Row] = []
    var chart: [Double] = []
    var needsYou = false
    var link: URL?
    /// Both only from `MenuLines`.
    var refreshes = false
    var dye: UInt32?

    var hasContent: Bool { [closed, title, value].contains { $0 != nil } || gauge != nil || !rows.isEmpty || !chart.isEmpty }

    /// To copy, as somebody would write it down.
    var text: String {
        ([title, value].compactMap { $0 } + rows.map { [$0.full ?? $0.label, $0.value, $0.link?.absoluteString].compactMap { $0 }.joined(separator: " | ") }).joined(separator: "\n")
    }
}

extension ScriptCard {
    /// nil for everything that is not one card, such as other JSON.
    init?(_ text: String) {
        guard text.utf8.count <= Self.sizeLimit, text.first(where: { !$0.isWhitespace }) == "{",
              let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        self.init(object)
    }

    init?(_ object: [String: Any]) {
        guard Self.number(object["card"]) == 1 else { return nil }
        closed = Self.line(object["closed"], limit: 16)
        symbol = Self.symbol(object["symbol"])
        title = Self.line(object["title"], limit: 60)
        value = Self.line(object["value"], limit: 80)
        gauge = Self.share(object["gauge"])
        rows = (object["rows"] as? [Any] ?? []).prefix(50).compactMap { row in
            guard let row = row as? [String: Any], let label = Self.line(row["label"], limit: 120) else { return nil }
            return Row(label: label, value: Self.line(row["value"], limit: 120), link: Self.link(row["link"]))
        }
        let numbers = (object["chart"] as? [Any] ?? []).suffix(60).compactMap(Self.number).filter { abs($0) < 1e12 }
        // One number is no chart.
        chart = numbers.count > 1 ? numbers : []
        needsYou = Self.isTrue(object["attention"])
        link = Self.link(object["link"])
    }

    /// A number may stand where words are expected, as in "value": 12.
    static func line(_ value: Any?, limit: Int) -> String? {
        let text = value as? String ?? number(value).map { _ in "\(value ?? "")" }
        return text.flatMap { UntrustedText.line(String($0.prefix(1000)), limit: limit) }
    }

    static func symbol(_ value: Any?) -> String? {
        line(value, limit: 60).flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil ? nil : $0 }
    }

    /// JSON has numbers and true, Foundation has only numbers.
    static func number(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite else { return nil }
        return number.doubleValue
    }

    static func isTrue(_ value: Any?) -> Bool { value as? Bool == true && number(value) == nil }

    /// 64 instead of 0.64 would be a full bar, so it is no bar.
    static func share(_ value: Any?) -> Double? { number(value).flatMap { (0...1).contains($0) ? $0 : nil } }

    /// A name before the host makes an address look like another one.
    static func link(_ value: Any?, schemes: Set<String> = ["https"]) -> URL? {
        guard let text = value as? String, text.utf8.count <= 2048, let url = URL(string: text),
              let scheme = url.scheme?.lowercased(), schemes.contains(scheme), url.host()?.isEmpty == false, url.user() == nil else { return nil }
        return url
    }
}
