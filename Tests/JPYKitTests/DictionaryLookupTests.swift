import Foundation
import Testing
@testable import JPYKit

@MainActor
@Suite struct DictionaryLookupTests {
    private let entry = "run | rʌn | verb (runs) 1 [no object] move at a speed: the dog ran | she ran. • run as a sport: I run. 2 pass about quickly: 30 Miles. noun an act. ORIGIN Old English rinnan."

    @Test func findsTheWord() {
        #expect(DictionaryLookup.word(in: "define  Ice cream ") == "Ice cream" && DictionaryLookup.word(in: "Meaning of run") == "run")
        #expect(DictionaryLookup.word(in: "define ") == nil && DictionaryLookup.word(in: "defined") == nil && DictionaryLookup.word(in: "run") == nil)
    }

    @Test func laysOutTheEntry() {
        let answer = DictionaryLookup.answer("run", entry)
        #expect(answer.question == "run (rʌn)" && answer.isLong)
        #expect(answer.copy == "verb (runs)\n1 [no object] move at a speed: the dog ran | she ran.\n• run as a sport: I run.\n2 pass about quickly: 30 Miles. noun an act.\n\nORIGIN Old English rinnan.")
        #expect(DictionaryLookup.answer("x", "one plain line").copy == "one plain line")
    }

    @Test func showsItAsTheAnswer() async throws {
        let bench = QuickBench()
        bench.definitions = ["run": entry]
        bench.model.query = "define run"
        try await eventually("the entry") { bench.model.sections.first?.title == "Answer" }
        bench.press()
        #expect(bench.copied.first?.hasPrefix("verb (runs)") == true)
        bench.model.query = "define xqzt"
        #expect(bench.model.sections.first?.title != "Answer")
    }

    @Test(arguments: [("20% off 80", "64"), ("12.5 % off 40", "35"), ("20% off (50 + 30)", "64"), ("20% of 80", "16")])
    func takesSomethingOff(_ sum: String, _ expected: String) throws {
        #expect(Calculator.format(try Calculator.evaluate(sum, locale: Locale(identifier: "en_US")).get()) == expected)
    }

    @Test func offAloneIsNotASum() { #expect(!Calculator.isSum("off 80") && !Calculator.isSum("8 off")) }
}
