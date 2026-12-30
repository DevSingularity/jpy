import Foundation

struct Snippet: Codable, Identifiable, Equatable {
    /// What the editor offers to put in. `Template` knows more, such as {date offset="+2d"}.
    static let parts = [("Date", "{date}"), ("Time", "{time}"), ("Clipboard", "{clipboard}"), ("Cursor", "{cursor}"), ("Blank", "{argument name=\"Name\"}")]

    var id = UUID()
    var name = ""
    /// Typing exactly this puts the snippet first.
    var keyword = ""
    var text = ""
    /// Set for text that was copied, where "{date}" is part of what was copied. nil fills in the placeholders.
    var keepsPlaceholders: Bool?

    static func hasPlaceholder(_ text: String) -> Bool { !Template(text, for: .snippet).isPlain }

    var isComplete: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !text.isEmpty }

    /// Asked before it is pasted.
    var blanks: [Blank] { keepsPlaceholders == true ? [] : Template(text, for: .snippet).blanks }

    func expanded(_ values: [String: String] = [:], from source: Template.Source) -> (text: String, stepsBack: Int) {
        keepsPlaceholders == true ? (text, 0) : Template(text, for: .snippet).filled(values, from: source)
    }
}
