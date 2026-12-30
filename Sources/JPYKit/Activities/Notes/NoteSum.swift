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
        let tail = line.dropLast().reversed().prefix { $0.isNumber || " +-−*×x/÷^%().,'’$€£¥₹".contains($0) }
        let words = line.dropLast(tail.count + 1), hasNumber = words.contains(where: \.isNumber)
        // "v2 + 3" and "1:30 + 2" do not begin where the digits do.
        if tail.last?.isNumber == true, let last = words.last, last.isLetter || (last == ":" && hasNumber) { return nil }
        var sum = String(tail.reversed().filter { !"$€£¥₹".contains($0) }).trimmingCharacters(in: .whitespaces)
        // A dash or an x that belongs to the words, as in "Seats - 4 * 12".
        while let first = sum.first, "+-−*×x/÷^%).,'’".contains(first), first != "-" && first != "−" || sum.dropFirst().first == " " {
            // In "4 nights * 120 + 80" the 4 belongs to the sum, so there is no telling what is meant.
            if hasNumber, "+-−*×x/÷^%".contains(first) { return nil }
            sum = sum.dropFirst().trimmingCharacters(in: .whitespaces)
        }
        guard Calculator.isSum(sum), case .success(let value) = Calculator.evaluate(sum, locale: locale) else { return nil }
        return Calculator.format(value, locale: locale)
    }
}
