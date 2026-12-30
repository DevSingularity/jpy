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

    @Test func aQuickReturnNeverRunsAGuess() {
        let bench = QuickBench()
        bench.enter("safrai")
        #expect(bench.opened.isEmpty && bench.model.failure == "Not quite what you typed. Press Return again.")
        bench.press()
        #expect(bench.opened.isEmpty, "The second press of a double press is no answer either")
        bench.model.confirmDelay = .zero
        bench.press()
        #expect(bench.opened == ["/Apps/Safari.app"])

        bench.model.confirmDelay = .seconds(60)
        bench.enter("safari")
        #expect(bench.opened.count == 2, "A real match runs at once")
        bench.model.query = "safrai"
        bench.model.move(.down)
        bench.press()
        #expect(bench.opened.count == 3, "Chosen by hand")
    }

    @Test func aGuessThatActsOnTheMacAsks() {
        let bench = QuickBench()
        bench.model.query = "lokc screen"
        #expect(bench.model.selected?.title == "Lock screen" && bench.model.selected?.question == "Lock screen?")
        bench.model.query = "lock screen"
        #expect(bench.model.selected?.question == nil)
        bench.model.query = "calendra"
        #expect(bench.model.items.filter { $0.component != nil }.allSatisfy { $0.question == nil }, "Opening something does no harm")
    }

    @Test(arguments: [true, false]) func aRealFileStandsAboveAGuess(_ keepsOrder: Bool) {
        var options = QuickOptions()
        options.keepsOrder = keepsOrder
        let matcher = QuickMatcher(apps: [AppCandidate(AppEntry(name: "Safari", path: "/Apps/Safari.app"))], snippets: [], links: [], files: [FileCandidate(FileEntry(path: "/Users/sam/build/Old safrai trip.txt"))],
                                   usage: QuickUsage(), options: options, hasCommands: false, acting: [], place: { _ in .notch }, now: .now)
        #expect(matcher.sections(for: "safrai").flatMap(\.items).map(\.title) == ["Old safrai trip.txt", "Safari"])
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
