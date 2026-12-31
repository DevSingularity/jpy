import AppKit
import CoreImage
import Testing
@testable import JPYKit

private let us = Locale(identifier: "en_US")

/// Languages of a made up Mac. Turns text around instead of translating it.
@MainActor
final class FakeTranslations {
    var ready: Set<String> = ["en", "de", "hi", "pt", "pt-PT"], languages = ["en", "en-IN", "de", "hi", "ja", "pt", "pt-PT", "zh", "zh-TW", "nb"]
    var guesses: [(id: String, chance: Double)] = [("en", 0.9)]
    var asked: [String] = [], fails = false

    func translator(_ preferred: [String] = ["en-US", "de-DE"], locale: Locale = us) -> Translator {
        Translator(engine: TranslationEngine(
            languages: { [self] in languages },
            // As on a real Mac, the English of India goes nowhere.
            status: { [self] source, target in source == target || [source, target].contains("en-IN") ? .unsupported : ready.isSuperset(of: [source, target]) ? .ready : .missing },
            guess: { [self] _, _ in guesses }, knows: { [self] _, language in language == guesses.first?.id },
            translate: { [self] text, source, target in
                asked.append("\(source) \(target) \(text)")
                if fails { throw CancellationError() }
                return String(text.reversed())
            }), preferred: preferred, locale: locale)
    }
}

@MainActor @Suite struct TranslatorTests {
    private let mac = FakeTranslations()

    private func read(_ text: String, _ translator: Translator) -> String? {
        translator.request(in: text).map { "\($0.text)|\($0.target?.id ?? "-")\($0.isLoose ? "|loose" : "")" }
    }

    @Test func readsWhatToTranslate() async {
        let translator = mac.translator()
        await translator.load()
        let expected = [
            "translate good morning to german": "good morning|de", "Translate Good morning into German": "Good morning|de", "translate good morning": "good morning|-", "translate “hello” in japanese": "hello|ja",
            "good morning in german": "good morning|de|loose", "translate back to me": "back to me|-", "translate this to norwegian": "this|nb", "translate this to traditional chinese": "this|zh-Hant",
            "translate this to chinese": "this|zh-Hans", "translate from paris to berlin to german": "from paris to berlin|de",
        ]
        for (text, found) in expected { #expect(read(text, translator) == found, "\(text)") }
        for text in ["translate", "translate ", "translate to german", "translator", "german", "in german", "log in", "sign in to mail", "5 km in miles", "5 in german", "notes from berlin in june", "calendar"] {
            #expect(read(text, translator) == nil, "\(text)")
        }
    }

    @Test func knowsLanguagesInTheLanguageOfTheMac() async {
        let translator = mac.translator(["de-DE", "en-US"], locale: Locale(identifier: "de_DE"))
        await translator.load()
        #expect(read("translate guten morgen to englisch", translator) == "guten morgen|en" && read("translate guten morgen to english", translator) == "guten morgen|en")
        #expect(read("translate hallo to chinesisch", translator) == "hallo|zh-Hans")
    }

    @Test func goesIntoTheOtherLanguageOfTheMac() async {
        let translator = mac.translator()
        #expect(await translator.translate("good") == .done("doog", pair("en", "de")))
        // Text in that language already goes the other way.
        mac.guesses = [("de", 0.99)]
        #expect(await translator.translate("gut") == .done("tug", pair("de", "en")))
        translator.chosen = "hi"
        #expect(await translator.translate("gut") == .done("tug", pair("de", "hi")))
        #expect(mac.asked == ["en de good", "de en gut", "de hi gut"])
        // A Mac with only English has nowhere to go without a name.
        mac.guesses = [("en", 1)]
        #expect(await mac.translator(["en-US"]).translate("good").message == "This is English already")
    }

    private func pair(_ source: String, _ target: String, _ written: String? = nil) -> TranslationPair {
        TranslationPair(source: TranslationLanguage(id: source), target: TranslationLanguage(id: target, regional: written), written: written)
    }

    @Test func usesTheWritingOfTheRegionOnlyWhereMacOSCan() async {
        #expect(await mac.translator(["en-GB", "pt-PT"]).translate("good") == .done("doog", pair("en", "pt", "pt-PT")))
        mac.guesses = [("hi", 1)]
        guard case .done(_, let back) = await mac.translator(["en-IN", "hi-IN"]).translate("नमस्ते") else { return #expect(Bool(false)) }
        #expect(back.written == "en" && back.target.regional == "en-IN")
    }

    @Test func saysWhyThereIsNoTranslation() async throws {
        let translator = mac.translator()
        await translator.load()
        let japanese = try #require(translator.request(in: "translate a to japanese")?.target)
        #expect(await translator.translate("good", to: japanese).message == "English to Japanese is not on this Mac yet")
        #expect(mac.asked.isEmpty)
        #expect(await translator.translate(String(repeating: "a", count: Translator.longest + 1)) == .tooLong)
        mac.fails = true
        #expect(await translator.translate("good") == .failed)
        mac.guesses = []
        #expect(await translator.translate("%%") == .unclear)
        mac.languages = []
        #expect(await mac.translator().translate("good") == .failed)
        #expect(!Translator(engine: nil).isOffered && Translator(engine: nil).request(in: "translate good to german") == nil)
    }

    /// One word fits many languages.
    @Test func aNamedLanguageIsNotTheOneItIsWrittenIn() async throws {
        let translator = mac.translator(["ja-JP"])
        await translator.load()
        let german = try #require(translator.request(in: "translate a to german")?.target)
        mac.guesses = [("de", 0.5), ("en", 0.3)]
        #expect(await translator.translate("hotel", to: german) == .done("letoh", pair("en", "de")))
        mac.guesses = [("de", 0.98), ("en", 0.01)]
        #expect(await translator.translate("guten Morgen", to: german) == .same(german))
    }
}

@Suite struct CurrencyTests {
    static let file = """
    <gesmes:Envelope><Cube><Cube time='2026-12-30'><Cube currency='USD' rate='1.0597'/><Cube currency='JPY' rate='172.23'/><Cube currency='GBP' rate='0.83448'/>
    <Cube currency='INR' rate='99.2725'/><Cube currency='IDR' rate='19604.82'/><Cube currency='CAD' rate='1.5303'/><Cube currency='NOK' rate='10.6225'/><Cube currency='DKK' rate='7.4758'/></Cube></Cube></gesmes:Envelope>
    """
    private let table = RateTable(Data(file.utf8), loaded: .distantPast)!

    @Test(arguments: [
        ("20 usd in eur", "18.87 EUR"), ("€20 in rupees", "1,985.45 INR"), ("20€ to inr", "1,985.45 INR"), ("$1,000.50 in £", "787.86 GBP"), ("2*10 dollars as euros", "18.87 EUR"), ("usd in eur", "0.94 EUR"),
        ("100 british pounds in us dollars", "126.99 USD"), ("1 idr in usd", "0.000054 USD"), ("5 kroner in eur", "0.47 EUR"), ("(10+10) usd in eur", "18.87 EUR"),
    ])
    func converts(_ text: String, _ expected: String) { #expect(CurrencyQuestion(text, locale: us)?.answer(table, locale: us)?.result == expected) }

    @Test func dollarsAndCrownsAreTheOnesAtHome() {
        #expect(CurrencyQuestion("$5 in eur", locale: Locale(identifier: "en_CA"))?.from == "CAD" && CurrencyQuestion("5 dollars in eur", locale: us)?.from == "USD")
        #expect(CurrencyQuestion("5 kr in eur", locale: Locale(identifier: "da_DK"))?.from == "DKK")
        #expect(CurrencyQuestion("1.234,50 us-dollar in euro", locale: Locale(identifier: "de_DE"))?.amount == Decimal(string: "1234.5"))
    }

    @Test func leavesEverythingElseAlone() {
        for text in ["20 usd", "usd", "20 pounds in kg", "5 km in miles", "won in 2024", "real in madrid", "20 usd in usd", "try in mail", "in eur", "20 in eur", "20 usd in", "a usd in eur", ""] { #expect(CurrencyQuestion(text, locale: us) == nil, "\(text)") }
    }

    @Test func namesItsSourceAndItsDay() throws {
        let answer = try #require(CurrencyQuestion("20 usd in eur", locale: us)?.answer(table, locale: us))
        #expect(answer.note == "1 USD is 0.9437 EUR, worked out from the rates of the European Central Bank for Dec 30, 2026.")
        #expect(answer.copy == "18.87 EUR" && CurrencyQuestion("2000 eur in inr", locale: us)?.answer(table, locale: us)?.copy == "198545.00 INR")
        #expect(CurrencyQuestion("20 usd in thb", locale: us)?.answer(table, locale: us) == nil)
    }

    @Test func readsOnlyARealTable() {
        for text in ["", "<html>", "time='2026-12-30'", Self.file.replacing("time='", with: "day='"), Self.file.replacing("rate='", with: "rate='-")] { #expect(RateTable(Data(text.utf8), loaded: .now) == nil) }
        #expect(RateTable(Data(Self.file.replacing("1.0597", with: "0").utf8), loaded: .now)?.rates["USD"] == nil)
    }
}

@MainActor @Suite final class ExchangeRatesTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-rates-\(UUID().uuidString)"), clock = TestClock()
    private var requests: [URLRequest] = [], body: String? = CurrencyTests.file

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func rates() -> ExchangeRates {
        ExchangeRates(folder: folder, now: { [clock] in clock.now }) { [unowned self] request in
            requests.append(request)
            guard let body else { throw URLError(.notConnectedToInternet) }
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
    }

    @Test func asksOnceADayAndWorksOffline() async {
        let first = rates()
        #expect(first.read() == nil && requests.isEmpty)
        async let one: Void = first.load(), two: Void = first.load()
        _ = await (one, two)
        await first.load()
        #expect(requests.count == 1 && first.table?.day == "2026-12-30")
        // Another start on the same day reads what is kept.
        let second = rates()
        await second.load()
        #expect(requests.count == 1 && second.table?.rates["USD"] == Decimal(string: "1.0597"))
        clock.now += 2 * 86_400
        body = nil
        await second.load()
        #expect(requests.count == 2 && second.table?.day == "2026-12-30", "The old ones stay")
        // A letter later it does not ask again, a press on Try again does.
        await second.load()
        #expect(requests.count == 2)
        await second.load(again: true)
        #expect(requests.count == 3)
    }
}

@MainActor @Suite struct PortTests {
    @Test func readsAPort() {
        #expect(PortProgram.port(in: "port 3000") == 3000 && PortProgram.port(in: "Port:80") == 80)
        for text in ["port", "port 0", "port 70000", "port 3000 notes", "import 3000", "report 12"] { #expect(PortProgram.port(in: text) == nil, "\(text)") }
    }

    /// A socket of the test itself, only on this Mac.
    @Test func findsWhoListens() throws {
        let socket = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(socket) }
        var address = sockaddr_in()
        (address.sin_family, address.sin_addr.s_addr, address.sin_len) = (sa_family_t(AF_INET), inet_addr("127.0.0.1"), UInt8(MemoryLayout<sockaddr_in>.size))
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let port = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer -> UInt16 in
                guard bind(socket, pointer, length) == 0, getsockname(socket, pointer, &length) == 0 else { return 0 }
                return UInt16(bigEndian: pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_port })
            }
        }
        #expect(port > 0 && PortProgram.listening(on: port).isEmpty, "Bound is not listening")
        #expect(listen(socket, 1) == 0)
        let found = try #require(PortProgram.listening(on: port).first)
        #expect(found.pid == getpid() && !found.name.isEmpty && !found.isPartOfMacOS && found.started > 0)
    }

    @Test func endsOnlyTheProgramItFound() async throws {
        let program = Process()
        program.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
        program.arguments = ["-l", "127.0.0.1", "0"]
        let port = UInt16.random(in: 40_000...60_000)
        program.arguments = ["-l", "127.0.0.1", "\(port)"]
        try program.run()
        defer { program.terminate() }
        try await eventually("the program listens") { !PortProgram.listening(on: port).isEmpty }
        var found = try #require(PortProgram.listening(on: port).first)
        #expect(found.pid == program.processIdentifier && found.name == "nc")
        let real = found
        // As if another program had got the number since.
        found.started += 1
        #expect(await found.end() && program.isRunning)
        #expect(await real.end())
        try await eventually("it ended") { !program.isRunning }
    }
}

@MainActor @Suite struct MadeAnswersTests {
    @Test func makesPasswords() {
        #expect(Password.length(in: "password 20") == 20 && Password.length(in: "Password 8") == 8)
        for text in ["password", "passwords", "password 4", "password 500", "password reset 20"] { #expect(Password.length(in: text) == nil, "\(text)") }
        let some = (0..<200).map { _ in Password.make(20) }
        #expect(Set(some).count == 200)
        #expect(some.allSatisfy { password in password.count == 20 && password.allSatisfy { $0.isASCII && !"0O1lI ".contains($0) } && password.contains(where: \.isLowercase) && password.contains(where: \.isUppercase) && password.contains(where: \.isNumber) && password.contains { !$0.isLetter && !$0.isNumber } })
    }

    @Test(arguments: ["https://example.com/a?b=1", "Grüße, 京都 👋", String(repeating: "word ", count: 200)])
    func aCodeSaysWhatWasTyped(_ text: String) throws {
        let picture = try #require(QRCode.picture(of: text)), image = try #require(CIImage(data: picture))
        let found = CIDetector(ofType: CIDetectorTypeQRCode, context: CIContext(options: [.useSoftwareRenderer: true]), options: nil)?.features(in: image).first as? CIQRCodeFeature
        #expect(found?.messageString == text && image.extent.width >= 600)
    }

    @Test func readsWhatTheCodeSays() {
        #expect(QRCode.text(in: "qr Hello there") == "Hello there" && QRCode.text(in: "QR x") == "x")
        #expect(QRCode.text(in: "qr ") == nil && QRCode.text(in: "qr") == nil && QRCode.text(in: "qrcode x") == nil && QRCode.picture(of: String(repeating: "a", count: 1201)) == nil)
    }
}

/// The same questions, typed into Search.
@MainActor @Suite struct LateAnswerTests {
    private let bench = QuickBench()

    private var first: QuickItem? { bench.model.items.first }

    private func waits(for title: String) async throws { try await eventually("\(title), not \(bench.model.items.map(\.title))") { first?.title == title } }

    @Test func translatesAndCopies() async throws {
        bench.model.links = QuickLink.standard
        bench.model.query = "translate good morning to german"
        #expect(first?.title == "Translating" && first?.isUsable == false)
        // Return is often faster, and must neither copy nothing nor send the words to a website.
        bench.press()
        #expect(bench.copied.isEmpty && bench.opened.isEmpty && bench.dismissals == 0)
        try await waits(for: "gninrom doog")
        bench.press()
        #expect(bench.copied == ["gninrom doog"] && bench.dismissals == 1)
    }

    @Test func onlyTheLastWordsAreTranslated() async throws {
        for text in ["translate a", "translate ab", "translate abc"] { bench.model.query = text }
        try await waits(for: "cba")
        #expect(bench.translations.asked == ["en de abc"])
        bench.model.query = "saf"
        #expect(first?.title == "Safari")
    }

    @Test func aLooseTranslationPushesNothingAway() async throws {
        bench.model.links = QuickLink.standard
        bench.model.setApps([AppEntry(name: "Recipes in German", path: "/Apps/R.app")])
        bench.model.query = "recipes in german"
        try await eventually("the translation") { bench.model.items.contains { $0.title == "sepicer" } }
        #expect(bench.model.items.map(\.title) == ["Recipes in German", "sepicer", "Search Google for “recipes in german”"] && bench.model.selected?.title == "Recipes in German")
        // Without a language it is not even above the web.
        bench.model.query = "recipes in japanese"
        try await eventually("the download") { bench.model.items.contains { $0.title.hasSuffix("not on this Mac yet") } }
        #expect(bench.model.items.map(\.id) == [QuickItem.webID, "answer"] && bench.model.selectedID == QuickItem.webID)
    }

    @Test func theWebWaitsForALooseTranslation() async throws {
        bench.model.links = QuickLink.standard
        bench.model.confirmDelay = .zero
        bench.model.fileWait = .seconds(30)
        bench.model.query = "good morning in german"
        bench.press()
        try await waits(for: "gninrom doog")
        try await Task.sleep(for: .milliseconds(30))
        #expect(bench.opened.isEmpty && bench.model.selected?.title == "gninrom doog")
    }

    @Test func aMissingLanguageLeadsToItsDownload() async throws {
        var settings = 0
        bench.model.editInSettings = { settings += 1 }
        bench.model.query = "translate good to japanese"
        try await waits(for: "English to Japanese is not on this Mac yet")
        #expect(bench.model.primaryTitle(first!, pastes: true) == "Download" && bench.model.secondaryTitle(first!, pastes: true) == nil && settings == 0 && bench.model.translator.wanted == nil)
        bench.press()
        #expect(settings == 1 && bench.model.translator.wanted?.name == "English to Japanese")
    }

    @Test func somebodysOwnKeywordComesFirst() async throws {
        bench.model.links = [QuickLink(name: "DeepL", keyword: "translate", address: "https://example.com/?q={query}")]
        bench.model.query = "translate good"
        #expect(first?.title == "Search DeepL for “good”")
        try await eventually("the translation") { bench.model.items.contains { $0.title == "doog" } }
        #expect(first?.title == "Search DeepL for “good”")
    }

    @Test func hiddenAnswersAskNothing() async throws {
        bench.model.options.hidden = [.answers]
        for text in ["translate good to german", "20 usd in eur", "port 3000"] { bench.model.query = text }
        try await Task.sleep(for: .milliseconds(400))
        #expect(bench.translations.asked.isEmpty && bench.requests == 0 && bench.ports.isEmpty)
    }

    @Test func convertsAndTriesAgain() async throws {
        bench.rates = nil
        bench.model.query = "20 usd in eur"
        #expect(first?.title == "Loading rates")
        try await waits(for: "Could not load the rates")
        bench.rates = CurrencyTests.file
        bench.press()
        try await eventually("the answer") { first?.title.hasSuffix(" EUR") == true }
        #expect(bench.requests == 2)
        bench.model.query = "200 usd in eur"
        #expect(first?.title.hasSuffix(" EUR") == true, "At once, from the table")
        #expect(bench.requests == 2)
    }

    @Test func normalWordsAskNobody() async throws {
        for text in ["report", "mail in", "translate", "passwords", "port", "euro", "qr", "budget in june", "log in"] { bench.model.query = text }
        try await Task.sleep(for: .milliseconds(400))
        #expect(bench.requests == 0 && bench.translations.asked.isEmpty && bench.ports.isEmpty && first?.id != "answer")
    }

    @Test func endsAProgramAfterAQuestion() async throws {
        bench.model.confirmDelay = .zero
        bench.model.query = "port 3000"
        try await waits(for: "End node")
        #expect(first?.detail == "Port 3000, ~/shop")
        bench.press()
        #expect(bench.model.question == "End node?" && bench.ended.isEmpty)
        bench.press()
        try await eventually("it ended") { bench.model.result == "It has ended. Port 3000 is free." }
        #expect(bench.ended == [7] && bench.dismissals == 0)
        bench.model.query = "port 81"
        try await waits(for: "None of your programs use port 81")
        bench.model.query = "port 5000"
        try await waits(for: "ControlCenter uses port 5000")
        #expect(first?.isUsable == false, "macOS starts it again")
    }

    @Test func aPasswordStaysTheSameUntilItIsCopied() async throws {
        bench.model.query = "password 20"
        let password = try #require(first?.title)
        #expect(password.count == 20 && first?.spoken == "New password")
        bench.model.options.keepsOrder.toggle()
        #expect(first?.title == password)
        bench.press()
        #expect(bench.copied == [password])
        bench.model.query = "password 21"
        #expect(first?.title.count == 21)
    }

    @Test func noHistoryKeepsAPassword() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        QuickEffects.write(QuickAnswer(symbol: "", question: "", result: "x", copy: "secret", use: .copyPrivately), on: board)
        #expect(board.string(forType: .string) == "secret" && board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true && ClipboardReader.isPrivate(board.types ?? []))
        // Pasted straight into an app it carries the same mark.
        bench.model.query = "password 12"
        bench.press(secondary: true)
        #expect(bench.pasteboard.types?.contains(.init("org.nspasteboard.ConcealedType")) == true && bench.pasteboard.string(forType: .string)?.count == 12)
    }

    @Test func aCodeIsCopiedAsAPictureAndPushesNoAppAway() async throws {
        bench.model.setApps([AppEntry(name: "QR Code Reader", path: "/Apps/Q.app")])
        bench.model.query = "qr code"
        try await eventually("the code") { bench.model.items.contains { $0.title == "QR code" } }
        #expect(bench.model.selected?.title == "QR Code Reader")
        bench.model.query = "qr https://example.com"
        try await waits(for: "QR code")
        #expect(bench.model.primaryTitle(first!, pastes: true) == "Copy picture")
        bench.press(secondary: true)
        #expect(bench.pasteboard.data(forType: .png)?.isEmpty == false && bench.pasteboard.string(forType: .string) == nil)
    }
}
