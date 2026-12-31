import AppKit
import Testing
@testable import JPYKit

@MainActor @Suite struct FullscreenAlertsTests {
    private static let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), housing: CGRect(x: 646, y: 924, width: 179, height: 32))
    private static let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1470, y: -200, width: 2560, height: 1440))

    private let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
    private let controller: NotchController

    /// The controller is never started, so no window reaches the screen.
    init() {
        TestWindows.refusesOtherProcesses
        services.loadDemo()
        services.preferences.values.display = .every
        controller = NotchController(services: services, connected: { [Self.laptop, Self.monitor] }) { _ in }
        controller.alerts.isBusy = { _ in false }
    }

    private func place(_ id: CGDirectDisplayID) throws -> IslandPlace { try #require(controller.islands[id]?.place) }

    @Test func aCallComesBackWithTheTimeAndJoinOnly() throws {
        controller.fill([1])
        #expect(controller.alerts.shown.isEmpty && !controller.alerts.isLooking, "Nothing starts")
        services.calendar.showDemoCall(minutesLate: -1)
        services.hud.show(HUDEvent(kind: .volume, symbol: "speaker", tint: .white, level: 0.5, text: "50"), for: 60)
        controller.alerts.look()
        #expect(controller.alerts.shown == [1])
        let shown = services.whileClosed(at: try place(1)), item = try #require(shown.items.first)
        #expect(shown.items.count == 1 && shown.hud == nil && shown.offer?.title == "Join")
        #expect(item.text == "in 1m" && item.leading == nil && !item.spokenText.contains("Design"))
        #expect(services.whileClosed(at: try place(2)).items.count > 1, "The other display carries on")
        let island = try #require(controller.islands[1])
        #expect(island.panel.frame.contains(services.layout(at: island.place).windowFrame(on: Self.laptop)))
    }

    /// Lunch with Sam at 12:30, with neither a place nor guests, stays quiet. The demo gives it a place here.
    @Test func aMeetingInARoomComesBackToo() throws {
        controller.fill([1])
        services.calendar.showDemoMeeting(place: nil)
        controller.alerts.look()
        #expect(controller.alerts.shown.isEmpty, "A block of your own time interrupts nobody")
        services.calendar.showDemoMeeting(place: "Studio 2, Harbour Street 14")
        controller.alerts.look()
        let shown = services.whileClosed(at: try place(1)), item = try #require(shown.items.first), offer = try #require(shown.offer)
        #expect(controller.alerts.shown == [1] && item.text == "now" && item.leading == nil && offer.title == "Dismiss")
        #expect(!item.spokenText.contains("Lunch") && !item.spokenText.contains("Studio"), "Others may see and hear it")
        offer.action()
        controller.alerts.look()
        #expect(controller.alerts.shown.isEmpty && services.calendar.compact == nil)
    }

    @Test func aMinuteAfterTheStartItHidesAgain() {
        controller.fill([1])
        services.calendar.showDemoCall(minutesLate: 1)
        controller.alerts.look()
        #expect(controller.alerts.shown == [1])
        services.calendar.showDemoCall(minutesLate: -4)
        controller.alerts.look()
        #expect(controller.alerts.shown.isEmpty && !controller.alerts.isLooking)
    }

    @Test func anEndedTimerIsDismissedThere() throws {
        controller.fill([1])
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        controller.alerts.look()
        let shown = services.whileClosed(at: try place(1)), offer = try #require(shown.offer)
        #expect(controller.alerts.shown == [1] && shown.items.map(\.text) == ["0:00"] && offer.title == "Dismiss")
        let layout = services.layout(at: try place(1)), button = try #require(layout.joinFrame(on: Self.laptop))
        #expect(button.width > offer.width && layout.islandFrame(on: Self.laptop).contains(button) && !button.intersects(Self.laptop.housing!))
        offer.action()
        controller.alerts.look()
        #expect(services.timer.countdown.phase == .idle && controller.alerts.shown.isEmpty)
    }

    @Test func aFilmOrARecordingKeepsItAwayUntilItIsOver() {
        controller.alerts.isBusy = { $0 == 1 }
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        controller.fill([1, 2])
        #expect(controller.alerts.shown == [2] && controller.alerts.isLooking)
        controller.alerts.isBusy = { $0 == 2 }
        controller.alerts.look()
        #expect(controller.alerts.shown == [1])
        controller.fill([])
        #expect(controller.alerts.shown.isEmpty && !controller.alerts.isLooking, "Out of full screen nothing has to be looked at")
    }

    @Test func theSwitchTurnsItOff() {
        #expect(PreferenceValues().showsAlertsInFullscreen)
        services.preferences.values.showsAlertsInFullscreen = false
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        controller.fill([1])
        #expect(controller.alerts.shown.isEmpty && !controller.alerts.isLooking)
        #expect(SettingsIndex.hits(for: "calls").contains { $0.row == "Come back for meetings and timers" })
        #expect(SetupFile.rules["showsAlertsInFullscreen"] != nil)
    }

    @Test func onlyAnotherAppHoldingTheDisplayAwakeCounts() {
        func hold(_ type: String, level: Int = 255) -> [[String: Any]] { [["AssertType": type, "AssertLevel": level]] }
        #expect(DisplayUse.isHeldAwake(by: [7: hold("PreventUserIdleDisplaySleep")], except: 1))
        #expect(DisplayUse.isHeldAwake(by: [7: hold("NoDisplaySleepAssertion")], except: 1))
        #expect(!DisplayUse.isHeldAwake(by: [7: hold("PreventUserIdleDisplaySleep")], except: 7), "Keep awake in jpy")
        #expect(!DisplayUse.isHeldAwake(by: [7: hold("PreventUserIdleSystemSleep")], except: 1), "Only the Mac")
        #expect(!DisplayUse.isHeldAwake(by: [7: hold("PreventUserIdleDisplaySleep", level: 0)], except: 1))
    }
}
