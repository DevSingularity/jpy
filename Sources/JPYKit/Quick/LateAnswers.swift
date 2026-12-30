import Foundation

/// What was found for words that take a moment to answer.
struct LateAnswer: Equatable {
    var items: [QuickItem]
    /// The words can mean something else too, so whatever matches by name stays above it.
    var isLoose = false
    /// Not an answer yet, only what it would take. Even the web comes before it.
    var isAside = false
}

/// Answers that take a moment: the dictionary, translations, currencies, ports and codes. Only what was typed last is worked on.
@MainActor
final class LateAnswers {
    let translator: Translator
    let rates: ExchangeRates
    /// Something was found after `ask` returned.
    var changed: () -> Void = {}
    private(set) var found: LateAnswer?
    private var programs: (UInt16) async -> [PortProgram]
    private let define: (String) async -> String?
    private var work: Task<Void, Never>?

    init(translator: Translator, rates: ExchangeRates, effects: QuickEffects) {
        (self.translator, self.rates, programs, define) = (translator, rates, effects.programs, effects.define)
    }

    func loadDemo() {
        translator.loadDemo()
        rates.loadDemo(RateTable(Data("<Cube time='2026-05-08'><c currency='USD' rate='1.0597'/><c currency='INR' rate='99.2725'/><c currency='GBP' rate='0.83448'/><c currency='JPY' rate='172.23'/><c currency='CHF' rate='0.9210'/>".utf8), loaded: .distantPast))
        programs = { [PortProgram(pid: 4242, name: "node", port: $0, folder: "~/Projects/shop")] }
    }

    /// True while something may still be found.
    var isLooking: Bool { work != nil }

    func cancel() {
        work?.cancel()
        (work, found) = (nil, nil)
    }

    func ask(_ query: String, again: Bool = false) {
        cancel()
        let text = query.trimmingCharacters(in: .whitespaces)
        // Every question has at least two words, and most of what is typed has one.
        guard text.contains(" "), text.utf8.count <= Translator.longest else { return }
        if let word = DictionaryLookup.word(in: text) { return look(up: word) }
        if let length = Password.length(in: text) {
            let password = Password.make(length)
            return found = answer(.init(symbol: "key.fill", question: "New password", result: password, copy: password, note: "Made on this Mac and kept nowhere. Copying it leaves it out of clipboard histories.", use: .copyPrivately))
        }
        if let port = PortProgram.port(in: text) { return look(at: port) }
        if let text = QRCode.text(in: text) { return draw(text) }
        if let question = CurrencyQuestion(text) { return convert(question, again: again) }
        if let request = translator.request(in: text) { translate(request, text) }
    }

    /// Tries once more after something failed.
    func retry(_ query: String) {
        ask(query, again: true)
        changed()
    }

    private func answer(_ answer: QuickAnswer, isLoose: Bool = false, isAside: Bool = false) -> LateAnswer {
        LateAnswer(items: [QuickItem(content: .answer(answer))], isLoose: isLoose, isAside: isAside)
    }

    private func waits(_ title: String, for question: String, symbol: String) -> LateAnswer { answer(.init(symbol: symbol, question: question, result: title, copy: "", use: .nothing)) }

    /// Every letter on the way is not a question, so it waits for a pause.
    private func later(after pause: Duration = .milliseconds(80), _ find: @escaping @MainActor () async -> LateAnswer?) {
        work = Task { [weak self] in
            try? await Task.sleep(for: pause)
            guard !Task.isCancelled else { return }
            let answer = await find()
            guard let self, !Task.isCancelled else { return }
            (work, found) = (nil, answer)
            changed()
        }
    }

    private func look(up word: String) {
        later { [weak self, define] in await define(word).flatMap { self?.answer(DictionaryLookup.answer(word, $0)) } }
    }

    // MARK: Ports

    private func look(at port: UInt16) {
        found = waits("Loading what uses it", for: "Port \(port)", symbol: "network")
        later { [weak self, programs] in
            let all = await programs(port)
            guard let self else { return nil }
            guard !all.isEmpty else {
                return answer(.init(symbol: "network", question: "Port \(port)", result: "None of your programs use port \(port)", copy: "", note: "macOS does not tell about programs of other people on this Mac.", use: .nothing))
            }
            return LateAnswer(items: all.prefix(5).map { program in
                guard program.isPartOfMacOS else { return QuickItem(content: .command(.end(program))) }
                return QuickItem(content: .answer(.init(symbol: "network", question: "Port \(port)", result: "\(program.name) uses port \(port)", copy: "", note: "It is part of macOS, which starts it again whenever it ends.", use: .nothing)))
            })
        }
    }

    // MARK: Codes

    private func draw(_ text: String) {
        found = waits("Loading the code", for: text, symbol: "qrcode")
        found?.isLoose = true
        later { [weak self] in
            let picture = await Task.detached(priority: .userInitiated) { QRCode.picture(of: text) }.value
            guard let picture else { return self?.answer(.init(symbol: "qrcode", question: text, result: "This is too long for a QR code", copy: "", use: .nothing), isLoose: true) }
            return self?.answer(.init(symbol: "qrcode", question: text, result: "QR code", copy: text, use: .copyPicture(picture)), isLoose: true)
        }
    }

    // MARK: Currencies

    private func convert(_ question: CurrencyQuestion, again: Bool) {
        let known = rates.read().flatMap { question.answer($0) }
        // Older rates say which day they are from, and give way to newer ones.
        found = known.map { answer($0) } ?? waits("Loading rates", for: "\(question.from) in \(question.to)", symbol: "banknote")
        guard again || rates.isDue || known == nil else { return }
        later(after: .milliseconds(150)) { [weak self, rates] in
            await rates.load(again: again)
            guard let self else { return nil }
            if let new = rates.table.flatMap({ question.answer($0) }) { return answer(new) }
            return answer(.init(symbol: "banknote", question: "\(question.from) in \(question.to)", result: "Could not load the rates", copy: "", note: "They come from the European Central Bank once a day. Check your internet connection.", use: .tryAgain))
        }
    }

    // MARK: Translations

    private func translate(_ request: Translator.Request, _ query: String) {
        if !request.isLoose { found = waits("Translating", for: request.text, symbol: "translate") }
        later(after: .milliseconds(250)) { [weak self, translator] in
            if !translator.hasLanguages {
                await translator.load()
                // Only now is it known which words are languages.
                guard translator.hasLanguages, let request = translator.request(in: query) else { return nil }
                return await self?.outcome(of: request)
            }
            return await self?.outcome(of: request)
        }
    }

    private func outcome(of request: Translator.Request) async -> LateAnswer? {
        let outcome = await translator.translate(request.text, to: request.target)
        switch outcome {
        case .done(let text, let pair):
            let line = text.split(whereSeparator: \.isNewline).joined(separator: " "), isLong = text.count > 60 || request.text.count > 120
            return answer(.init(symbol: "translate", question: isLong ? pair.name : request.text, result: line, copy: text, note: pair.name, isLong: isLong), isLoose: request.isLoose)
        case .missing(let pair):
            return answer(.init(symbol: "arrow.down.circle.fill", question: request.text, result: outcome.message, copy: "", note: "macOS downloads a language once, from Apple. After that it works without the internet.", use: .download(pair)), isAside: request.isLoose)
        // Words that only looked like a translation say nothing.
        case _ where request.isLoose: return nil
        case .same: return answer(.init(symbol: "translate", question: request.text, result: outcome.message, copy: "", note: "Add a language, such as \(request.text.count > 20 ? "to french" : "translate \(request.text) to french").", use: .nothing))
        case .failed: return answer(.init(symbol: "translate", question: request.text, result: outcome.message, copy: "", use: .tryAgain))
        case .impossible, .unclear, .tooLong: return answer(.init(symbol: "translate", question: request.text, result: outcome.message, copy: "", use: .nothing))
        }
    }
}
