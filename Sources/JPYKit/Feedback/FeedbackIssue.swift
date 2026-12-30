import Foundation

/// A new issue on GitHub, filled in through its address. Opening it sends nothing for others to read until somebody presses Create there.
struct FeedbackIssue: Equatable {
    var url: URL
    /// The address has no room for a long text. The rest goes along as a file.
    var isShortened: Bool

    static let page = "https://github.com/DevSingularity/jpy/issues/new"
    /// Measured in December 2026: GitHub answers a longer address with an error, and drops the text earlier for somebody who has to sign in first.
    static let limit = 6000
    static let textFile = "feedback.txt"
    static let more = "…\n\nThe whole text is in \(textFile)."

    init(kind: FeedbackKind, text: String, details: [String]) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func address(_ text: String) -> String {
            var fields = [("template", kind.form), ("title", Self.title(text)), ("text", text)]
            if !details.isEmpty { fields.append(("details", details.joined(separator: "\n"))) }
            return Self.page + "?" + fields.map { "\($0)=\(Self.encode($1))" }.joined(separator: "&")
        }
        func fits(_ address: String) -> Bool { "https://github.com/login?return_to=".count + Self.encode(address).count <= Self.limit }
        let whole = address(text)
        isShortened = !fits(whole)
        guard isShortened else { url = URL(string: whole)!; return }
        let letters = Array(text)
        var fitting = 0, tooMany = letters.count
        while tooMany - fitting > 1 {
            let middle = (fitting + tooMany) / 2
            if fits(address(String(letters[..<middle]) + Self.more)) { fitting = middle } else { tooMany = middle }
        }
        url = URL(string: address(String(letters[..<fitting]) + Self.more))!
    }

    /// The first line, cut between words.
    static func title(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard line.count > 72 else { return line }
        let start = line.prefix(72)
        return (start.lastIndex(of: " ").map { String(start[..<$0]) } ?? String(start)) + "…"
    }

    /// A plus for a space, which stays shorter when a sign-in page wraps the address once more.
    private static func encode(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~ ")
        return (text.addingPercentEncoding(withAllowedCharacters: plain) ?? "").replacing(" ", with: "+")
    }
}
