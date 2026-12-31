import Foundation

/// What one euro was worth on one day.
struct RateTable: Codable, Equatable {
    /// The day the rates are from.
    var day: String
    var rates: [String: Decimal]
    var loaded: Date

    /// Reads the daily file of the European Central Bank. nil when it is something else.
    init?(_ data: Data, loaded: Date) {
        let text = String(decoding: data, as: UTF8.self)
        guard let day = text.firstMatch(of: #/time=['"](\d{4}-\d{2}-\d{2})['"]/#) else { return nil }
        rates = ["EUR": 1]
        for match in text.matches(of: #/currency=['"]([A-Z]{3})['"]\s+rate=['"](\d{1,9}(?:\.\d{1,9})?)['"]/#).prefix(200) {
            if let rate = Decimal(string: String(match.2), locale: Locale(identifier: "en_US_POSIX")), rate > 0 { rates[String(match.1)] = rate }
        }
        guard rates.count > 5 else { return nil }
        (self.day, self.loaded) = (String(day.1), loaded)
    }

    func shownDay(_ locale: Locale = .current) -> String {
        guard let date = try? Date(day, strategy: .iso8601.year().month().day()) else { return day }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = .gmt
        return date.formatted(style)
    }
}

/// One table for the whole day. It is asked for only when somebody types a currency, and the question is always the same one.
@MainActor
final class ExchangeRates {
    static let request: URLRequest = {
        var request = URLRequest(url: URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!)
        // Left alone, these two would name the app, the system and the person's languages.
        request.setValue("RateTable/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }()

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private(set) var table: RateTable?
    private let file: JSONFile<RateTable>
    private let send: (URLRequest) async throws -> (Data, URLResponse)
    private let now: () -> Date
    private var hasRead = false
    private var loading: Task<Void, Never>?
    private var failed: Date?

    init(folder: URL, now: @escaping () -> Date = { .now }, send: ((URLRequest) async throws -> (Data, URLResponse))? = nil) {
        file = JSONFile(url: folder.appending(path: "exchange-rates.json"))
        self.now = now
        self.send = send ?? { try await Self.session.answer(to: $0, limit: 200_000) }
    }

    func loadDemo(_ table: RateTable?) { (self.table, hasRead, failed) = (table, true, .distantFuture) }

    /// What is on this Mac already.
    func read() -> RateTable? {
        if !hasRead { (table, hasRead) = (file.load(), true) }
        return table
    }

    /// False once today's table is here, and for a while after a failure, so typing does not ask again with every letter.
    var isDue: Bool {
        if let failed, now() < failed.addingTimeInterval(60) { return false }
        return table.map { !Calendar.current.isDate($0.loaded, inSameDayAs: now()) } ?? true
    }

    /// Several questions at once wait for the same answer.
    func load(again: Bool = false) async {
        if again { failed = nil }
        guard read() == nil || isDue, isDue else { return }
        let task = loading ?? Task {
            guard let (data, response) = try? await send(Self.request), (response as? HTTPURLResponse)?.statusCode == 200, let new = RateTable(data, loaded: now()) else { return failed = now() }
            (table, failed) = (new, nil)
            // Without it the next start asks once more, which is no reason to say anything.
            try? file.save(new)
        }
        loading = task
        await task.value
        loading = nil
    }
}

/// "20 usd in eur" and "€20 in rupees".
struct CurrencyQuestion: Equatable {
    var amount: Decimal
    var from: String
    var to: String

    /// What people call them, beside the code and the full name. Where several share a name the first is the usual one.
    private static let others: [(String, [String])] = [
        ("dollar dollars $ buck bucks", ["USD", "AUD", "CAD", "HKD", "NZD", "SGD"]), ("euro euros €", ["EUR"]), ("yen", ["JPY"]), ("¥", ["JPY", "CNY"]), ("pound pounds sterling quid £", ["GBP"]),
        ("us$", ["USD"]), ("a$ au$", ["AUD"]), ("c$ ca$", ["CAD"]), ("hk$", ["HKD"]), ("nz$", ["NZD"]), ("s$", ["SGD"]), ("r$ real reais reals", ["BRL"]), ("yuan renminbi rmb", ["CNY"]),
        ("krone kroner kr", ["NOK", "DKK", "SEK", "ISK"]), ("krona kronor", ["SEK", "ISK"]), ("koruna korunas kč", ["CZK"]), ("franc francs", ["CHF"]), ("forint forints", ["HUF"]), ("zloty zlotys złoty zł", ["PLN"]),
        ("leu lei", ["RON"]), ("lira liras ₺", ["TRY"]), ("rupiah rp", ["IDR"]), ("shekel shekels ₪", ["ILS"]), ("rupee rupees ₹ rs", ["INR"]), ("won ₩", ["KRW"]), ("peso pesos", ["MXN", "PHP"]), ("₱", ["PHP"]),
        ("ringgit rm", ["MYR"]), ("baht ฿", ["THB"]), ("rand", ["ZAR"]),
    ]
    private static let codes = "EUR USD JPY CZK DKK GBP HUF PLN RON SEK CHF ISK NOK TRY AUD BRL CAD CNY HKD IDR ILS INR KRW MXN MYR NZD PHP SGD THB ZAR".split(separator: " ").map(String.init)

    private static let names = names(locale: .current)

    private static func names(locale: Locale) -> [String: String] {
        var names: [String: String] = [:]
        for (words, codes) in others {
            let code = locale.currency.flatMap { own in codes.first { $0 == own.identifier } } ?? codes[0]
            for word in words.split(separator: " ") { names[String(word)] = code }
        }
        for code in codes {
            names[code.lowercased()] = code
            for name in [Locale(identifier: "en"), locale].compactMap({ $0.localizedString(forCurrencyCode: code)?.lowercased() }) { (names[name], names[name + "s"]) = (code, code) }
        }
        return names
    }

    /// nil for everything that does not name two currencies.
    init?(_ text: String, locale: Locale = .current) {
        guard text.count <= 200 else { return nil }
        let names = locale == .current ? Self.names : Self.names(locale: locale)
        let words = text.lowercased().split(separator: " ").map(String.init)
        for index in words.indices.dropFirst().dropLast() where ["in", "to", "as", "into", "="].contains(words[index]) {
            guard let to = names[words[(index + 1)...].joined(separator: " ")] else { continue }
            let source = words[..<index].joined(separator: " ")
            // The name stands before the number or behind it, and without a number it is one.
            let lead = source.prefix { !$0.isNumber && $0 != "(" && $0 != "-" }, tail = source.suffix(from: source.lastIndex { $0.isNumber || $0 == ")" }.map(source.index(after:)) ?? source.startIndex)
            for (name, rest) in [(lead, source.dropFirst(lead.count)), (tail, source.dropLast(tail.count))] {
                guard let from = names[name.trimmingCharacters(in: .whitespaces)], from != to else { continue }
                guard !rest.isEmpty else { (amount, self.from, self.to) = (1, from, to); return }
                if case .success(let amount) = Calculator.evaluate(String(rest), locale: locale) { (self.amount, self.from, self.to) = (amount, from, to); return }
            }
        }
        return nil
    }

    func answer(_ table: RateTable, locale: Locale = .current) -> QuickAnswer? {
        guard let one = table.rates[from], let other = table.rates[to] else { return nil }
        let value = amount / one * other
        guard !value.isNaN else { return nil }
        return QuickAnswer(symbol: "banknote", question: "\(Calculator.format(amount, locale: locale)) \(from)", result: "\(Self.shown(value, locale)) \(to)", copy: "\(Self.shown(value, locale, grouping: false)) \(to)",
                           note: "1 \(from) is \(Calculator.format(other / one, digits: 4, locale: locale)) \(to), worked out from the rates of the European Central Bank for \(table.shownDay(locale)).")
    }

    /// Two digits as on a price, and more for what is worth less than a cent.
    private static func shown(_ value: Decimal, _ locale: Locale, grouping: Bool = true) -> String {
        guard abs(value) >= Decimal(string: "0.01")!, abs(value) < Decimal(sign: .plus, exponent: 15, significand: 1) else { return Calculator.format(value, digits: 6, grouping: grouping, locale: locale) }
        return value.formatted(.number.precision(.fractionLength(2)).grouping(grouping ? .automatic : .never).locale(locale))
    }
}
