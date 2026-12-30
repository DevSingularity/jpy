import Testing
@testable import JPYKit

@MainActor @Suite struct QuickActionsTests {
    @Test func aTypedTimerReplacesTheRunningOne() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        #expect(services.perform(.timer(600)))
        #expect(services.perform(.timer(90)))
        #expect(services.timer.countdown.isRunning)
        #expect(services.timer.countdown.duration == 90)
        #expect(services.perform(.stopTimer))
        #expect(!services.timer.countdown.isRunning)
    }

    @Test func aTypedTaskLeavesAHalfTypedOneAlone() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.tasks.entryText = "Call Ma"
        #expect(!services.perform(.task("buy milk")))
        #expect(services.tasks.entryText == "Call Ma")
    }

    @Test func notesWaitUntilTheyAreLoaded() {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        #expect(!services.perform(.note("buy milk")))
        #expect(services.notes.text.isEmpty)
        services.notes.loadDemo()
        let before = services.notes.text
        #expect(services.perform(.note("buy milk")))
        #expect(services.notes.text == before + "\nbuy milk")
    }
}
