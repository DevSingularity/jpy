import Foundation
import Testing
@testable import JPYKit

/// An example that does not work would teach the wrong thing.
@Suite struct TypedExamplesTests {
    @Test func everyExampleWorksInSearch() {
        let time = TimeAnswer(now: ISO8601DateFormatter().date(from: "2026-03-11T09:30:00Z")!, zone: .gmt, locale: Locale(identifier: "en_GB"))
        for activity in ActivityID.allCases {
            for text in activity.typed {
                if let action = QuickAction.parse(text) {
                    #expect(action.activity == activity, "\(text)")
                } else if let command = GlobalAction.allCases.first(where: { $0.aliases.contains { $0.lowercased() == text } }) {
                    #expect(command.activity == activity, "\(text)")
                } else if CaptureAction.allCases.contains(where: { $0.title.lowercased() == text || $0.keywords.contains(text) }) {
                    #expect(activity == .capture, "\(text)")
                } else if QuickDevices.wanted(text) != nil {
                    #expect(activity == .devices, "\(text)")
                } else {
                    #expect(time.answer(text) != nil, "\(text)")
                }
            }
        }
        #expect([ActivityID.timer, .tasks, .notes, .clocks, .countdown].allSatisfy { !$0.typed.isEmpty })
    }
}
