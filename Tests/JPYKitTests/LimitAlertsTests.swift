import Foundation
import Testing
@testable import JPYKit

@Suite struct LimitAlertsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func limit(used: Double, resetsIn hours: Double) -> AgentLimit {
        AgentLimit(usedPercent: used, resetEpoch: now.timeIntervalSince1970 + hours * 3_600)!
    }

    @Test func warnsOncePerWindow() {
        var alerts = LimitAlerts()
        let limits = [AgentSource.claude: AgentLimits(fiveHour: limit(used: 90, resetsIn: 3))]
        #expect(alerts.next(limits: limits, sources: [.claude], now: now)?.reason == .runsOut)
        #expect(alerts.next(limits: limits, sources: [.claude], now: now) == nil)
        let later = [AgentSource.claude: AgentLimits(fiveHour: limit(used: 90, resetsIn: 8))]
        #expect(alerts.next(limits: later, sources: [.claude], now: now.addingTimeInterval(5 * 3_600)) != nil)
    }

    @Test func staysQuietEarlyOnPaceAndForHiddenTools() {
        var alerts = LimitAlerts()
        #expect(alerts.next(limits: [.codex: AgentLimits(fiveHour: limit(used: 30, resetsIn: 4.5))], sources: [.codex], now: now) == nil)
        #expect(alerts.next(limits: [.codex: AgentLimits(fiveHour: limit(used: 60, resetsIn: 1))], sources: [.codex], now: now) == nil)
        #expect(alerts.next(limits: [.codex: AgentLimits(fiveHour: limit(used: 95, resetsIn: 4))], sources: [.claude], now: now) == nil)
    }

    @Test func mentionsAnUnusedWeekAndEveryWarningInTurn() {
        var alerts = LimitAlerts()
        let limits = [AgentSource.codex: AgentLimits(weekly: limit(used: 20, resetsIn: 12)),
                      .claude: AgentLimits(fiveHour: limit(used: 90, resetsIn: 3))]
        #expect(alerts.next(limits: limits, sources: [.codex, .claude], now: now)?.event.words == "Codex 80% unused")
        #expect(alerts.next(limits: limits, sources: [.codex, .claude], now: now)?.event.words == "Claude 10% left")
        #expect(alerts.next(limits: limits, sources: [.codex, .claude], now: now) == nil)
    }

    @Test func saysOnceThatAUsedUpLimitIsBack() {
        func at(_ hours: Double) -> Date { now.addingTimeInterval(hours * 3_600) }
        var alerts = LimitAlerts()
        let used = [AgentSource.codex: AgentLimits(fiveHour: limit(used: 100, resetsIn: 1))]
        #expect(alerts.next(limits: used, sources: [.codex], now: now)?.reason == .runsOut)
        // An idle log says nothing more, not even its limits.
        #expect(alerts.next(limits: [:], sources: [.codex], now: at(0.9)) == nil)
        #expect(alerts.next(limits: [:], sources: [.codex], now: at(1))?.event.words == "Codex Limit is back")
        #expect(alerts.next(limits: used, sources: [.codex], now: at(1.1)) == nil)

        var asleep = LimitAlerts()
        _ = asleep.next(limits: used, sources: [.codex], now: now)
        #expect(asleep.next(limits: used, sources: [.codex], now: at(3)) == nil)

        var week = LimitAlerts()
        let both = [AgentSource.codex: AgentLimits(fiveHour: limit(used: 100, resetsIn: 1), weekly: limit(used: 100, resetsIn: 30))]
        for _ in 0..<2 { _ = week.next(limits: both, sources: [.codex], now: now) }
        #expect(week.next(limits: both, sources: [.codex], now: at(1)) == nil)
        #expect(week.next(limits: [:], sources: [.codex], now: at(30))?.reason == .back)
    }

    /// Menu bar icons stand right beside the island.
    @Test func aWarningIsNoWiderThanItsWords() {
        let event = LimitAlert(source: .codex, reason: .runsOut, remaining: 0).event
        #expect(NotchLayout.closed(.sample, items: [], hud: event).wing < 90)
    }

    /// Its width was once guessed from the number of letters, and "82%" got a third more room than it needs.
    @Test(arguments: ["82%", "Connected", "Mic muted"]) func anAlertTakesTheRoomTheSameWordsTakeWhileClosed(text: String) {
        let alert = HUDEvent(kind: .power, symbol: "bolt.fill", tint: Theme.green, text: text)
        let item = CompactItem(activity: .devices, symbol: "bolt.fill", tint: Theme.green, text: text)
        #expect(NotchLayout.closed(.sample, items: [], hud: alert).wing == NotchLayout.closed(.sample, items: [item], hud: nil).wing)
    }
}

private extension HUDEvent {
    var words: String { "\(leading ?? "") \(text)" }
}
