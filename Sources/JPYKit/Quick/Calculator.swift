import Foundation

/// Sums with brackets, powers and percentages. Decimal keeps 0.1 + 0.2 at 0.3.
enum Calculator {
    enum Failure: Error, Equatable { case notASum, divisionByZero, tooLarge, tooSmall }

    /// Forgives an unfinished sum, so the answer does not come and go while typing.
    static func evaluate(_ text: String, locale: Locale = .current) -> Result<Decimal, Failure> {
        guard text.count <= 200, let all = tokens(text, locale: locale) else { return .failure(.notASum) }
        var tokens = all
        while let last = tokens.last, last.isUnfinished { tokens.removeLast() }
        guard tokens.contains(where: \.isNumber) else { return .failure(.notASum) }
        var parser = Parser(tokens: tokens)
        do {
            let value = try parser.sum()
            guard parser.isAtEnd else { return .failure(.notASum) }
            return value.isNaN ? .failure(.tooLarge) : .success(value)
        } catch let failure as Failure { return .failure(failure) } catch { return .failure(.notASum) }
    }

    /// False for a plain number, which needs no answer.
    static func looksLikeASum(_ text: String) -> Bool {
        text.contains(where: \.isNumber) && text.contains { "+-−*×x/÷^%()".contains($0) } && !text.contains(#/^\s*\d{4}-\d{2}-\d{2}\s*$/#)
            && text.allSatisfy { $0.isNumber || $0.isWhitespace || "+-−*×xX/÷^%().,'’=٫".contains($0) || $0 == "o" || $0 == "f" }
    }

    /// False for "x86" and "1-2-3)", which only look like one, so they are still searched for.
    static func isSum(_ text: String) -> Bool { looksLikeASum(text) && evaluate(text) != .failure(.notASum) }

    static func format(_ value: Decimal, digits: Int = 10, grouping: Bool = true, locale: Locale = .current) -> String {
        let size = abs(value)
        if size >= Decimal(sign: .plus, exponent: 18, significand: 1) || (size > 0 && size < Decimal(sign: .plus, exponent: -digits, significand: 1)) {
            return value.formatted(.number.notation(.scientific).precision(.significantDigits(1...8)).locale(locale))
        }
        return value.formatted(.number.precision(.fractionLength(0...digits)).grouping(grouping ? .automatic : .never).locale(locale))
    }

    // MARK: Reading

    fileprivate enum Token: Equatable {
        case number(Decimal), plus, minus, times, divide, power, percent, of, open, close

        var isNumber: Bool { if case .number = self { true } else { false } }
        var isUnfinished: Bool { [.plus, .minus, .times, .divide, .power, .open, .of].contains(self) }
    }

    /// Reads digits of any script, such as ٣ and ३, and the Arabic decimal sign.
    private static func latinDigits(_ text: String, locale: Locale) -> String {
        String(text.map { character in
            if character == "٫" { return locale.decimalSeparator == "," ? "," : "." }
            guard character.unicodeScalars.first?.properties.numericType == .decimal, let value = character.wholeNumberValue else { return character }
            return Character(String(value))
        })
    }

    private static func tokens(_ text: String, locale: Locale) -> [Token]? {
        var result: [Token] = []
        let characters = Array(latinDigits(text.lowercased(), locale: locale))
        var index = 0
        while index < characters.count {
            let character = characters[index]
            switch character {
            case "+": result.append(.plus)
            case "-", "−": result.append(.minus)
            case "*", "×", "x":
                // ** is how many people write a power.
                if character == "*", result.last == .times, characters[index - 1] == "*" { result[result.count - 1] = .power } else { result.append(.times) }
            case "/", "÷": result.append(.divide)
            case "^": result.append(.power)
            case "%": result.append(.percent)
            case "(": result.append(.open)
            case ")": result.append(.close)
            case "=" where index == 0 || index == characters.count - 1: break
            // "20% off 80" is 80% of 80.
            case "o" where characters[index...].starts(with: "off"):
                guard result.popLast() == .percent, case .number(let less)? = result.popLast() else { return nil }
                result += [.number(100 - less), .percent, .of]
                index += 2
            case "o" where index + 1 < characters.count && characters[index + 1] == "f":
                result.append(.of)
                index += 1
            case _ where character.isWhitespace: break
            case _ where ("0"..."9").contains(character) || character == "." || character == ",":
                var end = index
                while end < characters.count, ("0"..."9").contains(characters[end]) || ".,'’".contains(characters[end]) { end += 1 }
                guard let number = number(String(characters[index..<end]), locale: locale) else { return nil }
                result.append(.number(number))
                index = end - 1
            default: return nil
            }
            index += 1
        }
        return result
    }

    /// Reads 1,234.5, 1,00,000 and, where people write it that way, 1.234,5.
    static func number(_ text: String, locale: Locale) -> Decimal? {
        let usesComma = locale.decimalSeparator == ","
        let point: Character = usesComma ? "," : ".", group: Character = usesComma ? "." : ","
        let text = text.filter { $0 != "'" && $0 != "’" }
        let parts = text.split(separator: point, omittingEmptySubsequences: false)
        guard parts.count <= 2, let whole = parts.first else { return nil }
        let groups = whole.split(separator: group, omittingEmptySubsequences: false)
        var digits = groups.joined()
        var fraction = parts.count == 2 ? String(parts[1]) : ""
        if groups.count > 1 {
            let middle = groups.dropFirst().dropLast()
            // Nobody groups after a leading zero, so 0.125 is a fraction everywhere.
            let isGrouped = (1...3).contains(groups[0].count) && groups[0].first != "0" && groups.last?.count == 3
                && (middle.allSatisfy { $0.count == 3 } || (groups[0].count < 3 && middle.allSatisfy { $0.count == 2 }))
            if !isGrouped {
                // Many keypads type a point even where a comma is usual.
                guard usesComma, groups.count == 2, parts.count == 1 else { return nil }
                digits = String(groups[0])
                fraction = String(groups[1])
            }
        }
        guard !(digits.isEmpty && fraction.isEmpty), (digits + fraction).allSatisfy({ ("0"..."9").contains($0) }) else { return nil }
        return Decimal(string: "\(digits.isEmpty ? "0" : digits).\(fraction.isEmpty ? "0" : fraction)", locale: Locale(identifier: "en_US_POSIX"))
    }

    // MARK: Working it out

    private struct Parser {
        let tokens: [Token]
        var index = 0

        init(tokens: [Token]) { self.tokens = tokens }

        var isAtEnd: Bool { index == tokens.count }
        private var next: Token? { index < tokens.count ? tokens[index] : nil }

        private mutating func take(_ token: Token) -> Bool {
            guard next == token else { return false }
            index += 1
            return true
        }

        mutating func sum() throws -> Decimal {
            var total = try product().value
            while true {
                let isPlus = next == .plus
                guard isPlus || next == .minus else { return total }
                index += 1
                let (value, isPercent) = try product()
                // 200 + 10% means ten percent of the 200.
                let change = isPercent ? try multiply(total, value) : value
                total = isPlus ? total + change : total - change
            }
        }

        private mutating func product() throws -> (value: Decimal, isPercent: Bool) {
            var (value, isPercent) = try signed()
            while let token = next {
                switch token {
                case .times, .of:
                    index += 1
                    value = try multiply(value, signed().value)
                case .divide:
                    index += 1
                    let divisor = try signed().value
                    guard divisor != 0 else { throw Failure.divisionByZero }
                    value = try checked(value / divisor, value.double / divisor.double)
                case .open: value = try multiply(value, signed().value)
                default: return (value, isPercent)
                }
                isPercent = false
            }
            return (value, isPercent)
        }

        private mutating func signed() throws -> (value: Decimal, isPercent: Bool) {
            if take(.minus) { let inner = try signed(); return (-inner.value, inner.isPercent) }
            if take(.plus) { return try signed() }
            var value = try atom()
            var isPercent = false
            while take(.percent) { value /= 100; isPercent = true }
            if take(.power) { return (try raise(value, to: signed().value), false) }
            return (value, isPercent)
        }

        private mutating func atom() throws -> Decimal {
            if case .number(let value) = next { index += 1; return value }
            guard take(.open) else { throw Failure.notASum }
            let value = try sum()
            // A missing bracket at the very end is fine.
            guard take(.close) || isAtEnd else { throw Failure.notASum }
            return value
        }

        private func multiply(_ a: Decimal, _ b: Decimal) throws -> Decimal { try checked(a * b, a.double * b.double) }

        /// Decimal loses its digits, or wraps round to something huge, when a result is very small. A Double notices.
        private func checked(_ exact: Decimal, _ estimate: Double) throws -> Decimal {
            guard estimate != 0 else { return 0 }
            guard abs(estimate) < 1e100 else { throw Failure.tooLarge }
            guard abs(estimate) > 1e-100 else { throw Failure.tooSmall }
            if !exact.isNaN, abs(exact.double - estimate) <= abs(estimate) * 1e-12 { return exact }
            return Decimal(string: String(estimate)) ?? .nan
        }

        private func raise(_ base: Decimal, to exponent: Decimal) throws -> Decimal {
            let power = exponent.double
            if base == 0, power < 0 { throw Failure.divisionByZero }
            let estimate = Foundation.pow(base.double, power)
            guard !estimate.isNaN else { throw Failure.notASum }
            guard abs(estimate) < 1e100 else { throw Failure.tooLarge }
            if power == power.rounded(), abs(power) <= 400 {
                var result = Decimal(1)
                for _ in 0..<Int(abs(power)) { result *= base }
                return try checked(power < 0 && result != 0 ? 1 / result : result, estimate)
            }
            return try checked(.nan, estimate)
        }
    }
}

private extension Decimal {
    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}
