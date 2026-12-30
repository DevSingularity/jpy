import Foundation

/// The blanks of one result, asked one after the other before it runs.
struct QuickFilling: Equatable {
    enum Step: Equatable { case asks, isMissing(String), isDone }

    let item: QuickItem
    let blanks: [Blank]
    var isSecondary: Bool
    private(set) var index: Int
    private var texts: [String: String]
    /// The place among `choices`.
    private(set) var choice = 0
    /// The one blank is the word that finds the result from now on.
    var isKeyword = false

    /// `known` are blanks that were typed behind the keyword. nil when nothing has to be asked.
    init?(_ item: QuickItem, _ blanks: [Blank], known: [String: String] = [:], isSecondary: Bool) {
        let isAsking = known.isEmpty ? !blanks.isEmpty : blanks.contains { known[$0.id] == nil && $0.usual == nil }
        guard isAsking, let first = blanks.firstIndex(where: { known[$0.id] == nil }) else { return nil }
        (self.item, self.blanks, self.isSecondary, index, texts) = (item, blanks, isSecondary, first, known)
        chooseUsual()
    }

    init(keywordOf item: QuickItem, now: String) {
        let blank = Blank(id: "keyword", title: "Keyword", usual: "")
        (self.item, blanks, isSecondary, index, texts, isKeyword) = (item, [blank], false, 0, [blank.id: now], true)
    }

    var blank: Blank { blanks[index] }
    var isLast: Bool { index == blanks.count - 1 }

    var text: String {
        get { texts[blank.id] ?? "" }
        set { (texts[blank.id], choice) = (newValue, 0) }
    }

    /// The ones that fit what is typed.
    var choices: [String] {
        let wanted = SearchText(text)
        // Coming back to a blank, all of them are there again.
        guard !wanted.characters.isEmpty, !blank.choices.contains(text) else { return blank.choices }
        return blank.choices.filter { SearchText($0).score(wanted) != nil }
    }

    /// Without the usual ones, which the text brings along itself.
    var values: [String: String] { texts }

    var spoken: String {
        let place = blanks.count > 1 ? ", \(index + 1) of \(blanks.count)" : ""
        return blank.title + place + (choices.indices.contains(choice) ? ", \(choices[choice])" : "")
    }

    /// What stands beside the name of a blank.
    func shown(_ blank: Blank) -> String? {
        let highlighted = blank.id == self.blank.id && !blank.choices.isEmpty && choices.indices.contains(choice) ? choices[choice] : nil
        let text = highlighted ?? texts[blank.id].flatMap { $0.isEmpty ? nil : $0 } ?? blank.usual.flatMap { $0.isEmpty ? nil : $0 }
        return blank.isSecret ? text.map { String(repeating: "•", count: min($0.count, 12)) } : text
    }

    mutating func next() -> Step {
        if !blank.choices.isEmpty {
            guard choices.indices.contains(choice) else { return .isMissing("Choose one from the list.") }
            texts[blank.id] = choices[choice]
        } else if text.isEmpty, blank.usual == nil { return .isMissing("\(blank.title) is still empty.") }
        guard !isLast else { return .isDone }
        go(to: index + 1)
        return .asks
    }

    mutating func back() { if index > 0 { go(to: index - 1) } }

    /// Among the choices, or among the blanks when there are none.
    mutating func move(by offset: Int) {
        guard blank.choices.isEmpty else {
            let count = choices.count
            return choice = count == 0 ? 0 : (choice + offset + count) % count
        }
        if offset < 0 { back() } else { _ = next() == .isDone }
    }

    private mutating func go(to place: Int) {
        index = place
        chooseUsual()
    }

    private mutating func chooseUsual() {
        let value = text.isEmpty ? blank.usual : text
        choice = value.flatMap(blank.choices.firstIndex) ?? 0
    }
}
