import Foundation

/// The answer to a line that ends in "=", such as "Rent 1200 + 80 =".
struct NoteSum: Equatable {
    /// Where the answer goes: the end of the line.
    var end: Int
    var answer: String
    /// "=" needs a space before the answer, "= " has one.
    var needsSpace: Bool

    var insertion: String { (needsSpace ? " " : "") + answer }

    static func all(in text: String, locale: Locale = .current) -> [NoteSum] {
        guard text.contains("=") else { return [] }
        let string = text as NSString
        var sums: [NoteSum] = []
        string.enumerateSubstrings(in: NSRange(location: 0, length: string.length), options: [.byLines]) { line, range, _, _ in
            guard let line, let answer = answer(to: line, locale: locale) else { return }
            sums.append(NoteSum(end: NSMaxRange(range), answer: answer, needsSpace: line.hasSuffix("=")))
        }
        return sums
    }

    /// Words before the sum say what it is for and are left out.
    static func answer(to line: String, locale: Locale = .current) -> String? {
        let line = line.trimmingCharacters(in: .whitespaces)
        guard line.hasSuffix("=") else { return nil }
        let money = line.dropLast().filter { !"$€£¥₹".contains($0) }
        var sum = String(money.reversed().prefix { $0.isNumber || " +-−*×x/÷^%().,'’".contains($0) }.reversed()).trimmingCharacters(in: .whitespaces)
        // A dash or an x that belongs to the words, as in "Seats - 4 * 12".
        while let first = sum.first, "+-−*×x/÷^%).,'’".contains(first), first != "-" && first != "−" || sum.dropFirst().first == " " {
            sum = sum.dropFirst().trimmingCharacters(in: .whitespaces)
        }
        guard Calculator.isSum(sum), case .success(let value) = Calculator.evaluate(sum, locale: locale) else { return nil }
        return Calculator.format(value, locale: locale)
    }
}
