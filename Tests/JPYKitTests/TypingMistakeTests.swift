import Foundation
import Testing
@testable import JPYKit

@MainActor
@Suite struct TypingMistakeTests {
    @Test(arguments: [
        ("safri", "safari", 1), ("safrai", "safari", 1), ("sarafi", "safari", nil), ("calndar", "calendar", 1), ("clandar", "calendar", nil), ("calender", "calendar", 1), ("mial", "mail", 1), ("mars", "maps", nil),
        ("slakc", "slack", 1), ("asfari", "safari", 1), ("bafari", "safari", nil), ("screnshoot", "screenshot", 2), ("calnedr", "calendar", nil), ("spotfiy", "spotify", 1), ("abc", "abd", nil),
    ] as [(String, String, Int?)])
    func countsWhatWentWrong(_ typed: String, _ word: String, _ expected: Int?) { #expect(TypingMistake.count(Array(typed), in: Array(word)) == expected) }

    @Test func theRestOfTheWordCanBeMissing() { #expect(TypingMistake.count(Array("calnd"), in: Array("calendar")) == 1) }

    @Test func searchFindsWhatWasMeant() {
        let bench = QuickBench()
        for (typed, meant) in [("safrai", "Safari"), ("calendra", "Calendar"), ("salck", "Slack")] {
            bench.model.query = typed
            #expect(bench.model.selected?.title == meant, "\(typed)")
        }
        bench.model.query = "safrai xq"
        #expect(bench.model.selected?.title != "Safari", "Every word counts")
    }

    @Test func aRealMatchNeverGivesWay() {
        let bench = QuickBench()
        bench.model.setApps(["Slack", "Slick"].map { AppEntry(name: $0, path: "/Apps/\($0).app") })
        bench.model.query = "slack"
        #expect(bench.model.items.map(\.title).contains("Slick") == false && bench.model.selected?.title == "Slack")
    }

    // MARK: Clipboard

    private func item(_ text: String, _ age: Double) -> ClipboardItem { ClipboardItem(id: text, kind: .text, text: text, source: .unknown, date: Date(timeIntervalSince1970: 1_000_000 - age)) }

    @Test func theClipboardFindsWhatWasMeant() async {
        let items = ["Invoice for the kitchen", "Address of the restaurant", "An invoice again", "Nothing here"].enumerated().map { item($1, Double($0)) }
        #expect(ClipboardRanking.close(to: "invioce", in: items).map(\.text) == ["Invoice for the kitchen", "An invoice again"])
        #expect(ClipboardRanking.close(to: "restuarant adress", in: items).map(\.text) == ["Address of the restaurant"])
        #expect(ClipboardRanking.close(to: "invioce restaurant", in: items).isEmpty && ClipboardRanking.close(to: "xy", in: items).isEmpty)

        let finder = ClipboardFinder()
        finder.update(items)
        finder.query = "invioce"
        await finder.settled()
        #expect(finder.results.count == 2 && finder.rows.first == .header("Close to what you typed", id: "close"))
        finder.query = "invoice"
        await finder.settled()
        #expect(finder.results.count == 2 && finder.rows.first?.item != nil)
    }

    /// Each swap, slip, loss and extra letter at each place is found, so no way of cutting the word loses one.
    @Test(arguments: ["Slack", "Invoice", "Kitchens", "Screenshot"]) func findsEverySingleMistake(_ word: String) {
        let letters = Array(word.lowercased()), items = [item("The \(word), at last", 0)]
        for place in letters.indices.dropFirst() {
            var lost = letters, extra = letters, wrong = letters
            lost.remove(at: place)
            extra.insert("q", at: place)
            wrong[place] = "q"
            var tries = [extra, wrong] + (lost.count > 4 ? [lost] : [])
            if place + 1 < letters.count, letters[place] != letters[place + 1] {
                var swapped = letters
                swapped.swapAt(place, place + 1)
                tries.append(swapped)
            }
            for typed in tries.map({ String($0) }) { #expect(!ClipboardRanking.close(to: typed, in: items).isEmpty, "\(typed)") }
        }
    }

    @Test func tenThousandCopiesAreSearchedInAMoment() {
        let line = "The quarterly numbers for the kitchen and the restaurant are in the shared folder, with an invoice for each. "
        let items = (0..<10_000).map { item(String(repeating: line, count: $0 % 8 + 1) + "\($0)", Double($0)) }
        let clock = ContinuousClock()
        let slowest = [clock.measure { _ = ClipboardRanking.close(to: "resturaunt", in: items) }, clock.measure { _ = ClipboardRanking.close(to: "zebrafsh", in: items) }]
        // Fifty times what the app takes, because tests are not optimised and share a busy Mac.
        #expect(slowest.allSatisfy { $0 < .seconds(3) }, "\(slowest)")
        print("close:", slowest)
    }
}
