import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// What one component does because of another.
@MainActor @Suite(.serialized) struct TogetherTests {
    private func demo() -> Services {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        return services
    }

    // MARK: Mirror before a call

    @Test func mirrorIsOfferedInTheLastMinutesBeforeACall() throws {
        let services = demo()
        services.preferences.values.compactOrder = [.calendar]
        #expect(services.whileClosed().offer == nil, "Five minutes before is too early")
        services.calendar.showDemoCall(minutesLate: -2)
        var revealed: [ActivityID] = []
        services.reveal = { revealed.append($0) }
        let offer = try #require(services.whileClosed().offer)
        #expect(offer.title == "Mirror" && services.layout().hasJoin)
        offer.action()
        #expect(revealed == [.mirror])
        services.calendar.showDemoCall(minutesLate: -4)
        #expect(services.whileClosed().offer?.title == "Join")
    }

    @Test func mirrorStaysAwayWhereItWouldNotHelp() {
        let services = demo()
        services.preferences.values.compactOrder = [.calendar]
        services.calendar.showDemoCall(minutesLate: -2)
        services.state.hasFreeCamera = false
        #expect(services.mirrorOffer == nil, "No camera, or another app uses it")
        services.state.hasFreeCamera = true
        services.preferences.values.calendarOptions.offersMirror = false
        #expect(services.mirrorOffer == nil)
        services.preferences.values.calendarOptions.offersMirror = true
        #expect(services.mirrorOffer != nil)
        services.preferences.values.remove(.mirror)
        #expect(services.mirrorOffer == nil, "Not in use")
        let timerFirst = demo()
        timerFirst.calendar.showDemoCall(minutesLate: -2)
        #expect(timerFirst.whileClosed().offer == nil, "A running timer keeps its place")
    }

    // MARK: Focus holds alerts

    private func alert(_ text: String) -> HUDEvent { HUDEvent(kind: .limit, symbol: "terminal", tint: .white, level: nil, text: text) }

    @Test func alertsWaitForTheEndOfTheRound() async throws {
        var shown: [String] = []
        let alerts = HeldAlerts(pause: .zero) { event, _ in shown.append(event.text) }
        alerts.say(alert("before"), for: 0)
        #expect(shown == ["before"])
        alerts.isHolding = true
        for text in ["a", "b", "c", "b", "d"] { alerts.say(alert(text), for: 0) }
        #expect(shown == ["before"] && alerts.waiting.map(\.event.text) == ["c", "b", "d"])
        (alerts.isHolding, alerts.isCovered) = (false, true)
        for _ in 0..<5 { await Task.yield() }
        #expect(shown == ["before"], "The open panel would hide them")
        alerts.isCovered = false
        try await eventually("each one is said") { shown == ["before", "c", "b", "d"] && alerts.waiting.isEmpty }
        try await eventually("and then it is as before") {
            alerts.say(alert("later"), for: 0)
            return alerts.waiting.isEmpty && shown.last == "later"
        }
    }

    @Test func aSecondRoundKeepsTheRest() async throws {
        var shown: [String] = []
        let alerts = HeldAlerts(pause: .zero) { event, _ in shown.append(event.text) }
        alerts.isHolding = true
        ["a", "b"].forEach { alerts.say(alert($0), for: 0.2) }
        alerts.isHolding = false
        try await eventually("the first one is said") { shown == ["a"] }
        alerts.isHolding = true
        try await Task.sleep(for: .milliseconds(400))
        #expect(shown == ["a"] && alerts.waiting.count == 1)
    }

    @Test func whatComesUnderTheOpenPanelIsSaidOnceItCloses() async throws {
        var shown: [String] = []
        let alerts = HeldAlerts(pause: .zero) { event, _ in shown.append(event.text) }
        alerts.isCovered = true
        alerts.say(alert("a"), for: 0)
        #expect(shown.isEmpty && alerts.waiting.count == 1)
        alerts.isCovered = false
        try await eventually("said") { shown == ["a"] && alerts.waiting.isEmpty }
    }

    /// Locked, asleep or behind a full screen app. Nothing looks on a timer, only when one of these ends.
    @Test func whatComesWhileNobodyCanSeeItWaits() async throws {
        var shown: [String] = [], isSeen = false, looks = 0
        let clock = TestClock(), center = NotificationCenter(), unlocked = Notification.Name("unlocked")
        let alerts = HeldAlerts(pause: .zero, sights: [(center, unlocked)], clock: { clock.now }, canBeSeen: { looks += 1; return isSeen }) { event, _ in shown.append(event.text) }
        #expect(!alerts.isWatching)
        alerts.say(alert("evening"), for: 0)
        clock.now += HeldAlerts.shelfLife + 1
        ["a", "b", "a"].forEach { alerts.say(alert($0), for: 0) }
        #expect(shown.isEmpty && alerts.isWatching && alerts.waiting.map(\.event.text) == ["b", "a"], "What is long over is gone")
        let before = looks
        try await Task.sleep(for: .milliseconds(100))
        #expect(looks == before)
        isSeen = true
        center.post(name: unlocked, object: nil)
        try await eventually("each one is said once") { shown == ["b", "a"] && alerts.waiting.isEmpty }
        #expect(!alerts.isWatching)
    }

    /// An app that leaves full screen still fills the display when macOS says so.
    @Test func looksAgainOnceTheDisplayHasSettled() async throws {
        var shown: [String] = [], isSeen = false
        let center = NotificationCenter(), left = Notification.Name("left")
        let alerts = HeldAlerts(pause: .zero, sights: [(center, left)], canBeSeen: { isSeen }) { event, _ in shown.append(event.text) }
        alerts.say(alert("a"), for: 0)
        center.post(name: left, object: nil)
        try await Task.sleep(for: .milliseconds(100))
        #expect(shown.isEmpty)
        isSeen = true
        try await eventually("said") { shown == ["a"] }
    }

    /// An app with a full screen of its own changes no Space and stays in front when it leaves. Only the look at its window tells.
    @Test func anAlertComesOnceAnAppGivesTheDisplayBack() async throws {
        let services = demo(), display = NotchDisplay(id: 1, frame: CGRect(x: -20000, y: 0, width: 1470, height: 956))
        TestWindows.refusesOtherProcesses
        let notch = NotchController(services: services, connected: { [display] }) { _ in }
        var isSeen = false
        services.devices.canBeSeen = { isSeen }
        notch.fill([1])
        services.alerts.say(alert("late"), for: 1)
        #expect(services.alerts.isWatching && services.hud.current == nil)
        isSeen = true
        notch.fill([])
        try await eventually("said") { services.hud.current?.text == "late" }
    }

    @Test func theNotchTellsWhetherAlertsCanBeSeen() {
        let services = demo()
        services.devices.canBeSeen = { false }
        services.alerts.say(alert("locked"), for: 1)
        #expect(services.alerts.waiting.count == 1 && services.hud.current == nil)
        #expect(HeldAlerts.sights.contains { $0.name.rawValue == "com.apple.screenIsUnlocked" } && HeldAlerts.sights.contains { $0.name == NSWorkspace.activeSpaceDidChangeNotification })
    }

    /// Two at once would leave the first one no time to be read.
    @Test func twoAtOnceTakeTurns() async throws {
        var shown: [String] = []
        let alerts = HeldAlerts(pause: .zero) { event, _ in shown.append(event.text) }
        ["a", "b", "a"].forEach { alerts.say(alert($0), for: 0.1) }
        #expect(shown == ["a"])
        try await eventually("then the other, and nothing twice") { shown == ["a", "b"] && alerts.waiting.isEmpty }
    }

    @Test func onlyFocusHolds() {
        let services = demo()
        services.timer.cancelTimer()
        #expect(!services.holdsAlerts)
        services.timer.startTimer()
        #expect(!services.holdsAlerts, "A plain timer is for eggs")
        services.timer.startFocus()
        #expect(services.holdsAlerts)
        services.preferences.values.timerOptions.holdsAlerts = false
        #expect(!services.holdsAlerts)
        services.preferences.values.timerOptions.holdsAlerts = true
        services.timer.pauseTimer()
        #expect(!services.holdsAlerts)
        services.timer.startBreak()
        #expect(!services.holdsAlerts)
        services.timer.showDemoEnd(of: .focus(minutes: 25))
        #expect(services.holdsAlerts, "They would cover the offer of a break")
    }

    // MARK: What was copied

    private static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 10))!

    private func offer(_ text: String, age: TimeInterval = 60, kind: ClipboardItem.Kind = .text, acting: Set<ActivityID> = [.calendar]) -> QuickItem? {
        CopiedOffer.item(for: ClipboardItem(id: "a", kind: kind, text: text, source: .unknown, date: Self.now - age), at: Self.now, acting: acting)
    }

    @Test(arguments: ["Lunch with Sam Friday 1pm", "Dentist\n12 March 2026 at 14:30", "Team dinner tomorrow at 7pm", "Launch party 20 March 2026"])
    func aDateIsOfferedToCalendar(text: String) {
        let words = text.replacing("\n", with: " ")
        #expect(offer(text)?.content == .action(.eventDraft(words)))
        #expect(offer(text, acting: []) == nil, "Calendar is not in use")
        #expect(offer(text, age: 301) == nil && offer(text, age: -5) == nil && offer(text, kind: .link) == nil)
    }

    @Test(arguments: ["buy milk", "tomorrow at 5pm", "let start = 10:30;", "2026-03-12 10:30:22 error: no such file", "https://example.com/12-march", "Meeting was 9 March 2026 at 3pm", "4821", "Version 2.10",
                      "{\"date\": \"12 March 2026\"}", String(repeating: "Lunch tomorrow at 1pm. ", count: 10)])
    func mostCopiesOfferNothing(text: String) { #expect(offer(text) == nil) }

    @Test func anAddressIsOfferedToMaps() throws {
        let item = try #require(offer("1 Infinite Loop\nCupertino, CA 95014", acting: []))
        guard case .link(let link, let query) = item.content else { Issue.record("Not a link"); return }
        #expect(link == .maps && query == "1 Infinite Loop, Cupertino, CA 95014")
        #expect(link.url(for: query)?.scheme == "maps" && !item.isRemembered && item.secondaryTitle(pastes: true) == nil)
        #expect(offer("Hi Sam, please send the signed papers and the two keys to 1 Infinite Loop, Cupertino, CA 95014 before the end, thanks") == nil)
    }

    @Test func theOfferIsNeverTheFirstRow() throws {
        let model = demo().quick
        let usual = model.selectedID
        model.offerDemo("Lunch with Sam Friday 1pm")
        #expect(model.sections.map(\.title) == ["Components", "Just copied", "Recent"] && model.selectedID == usual)
        #expect(model.numbered.first?.content == .action(.eventDraft("Lunch with Sam Friday 1pm")))
        model.query = "cal"
        #expect(!model.sections.map(\.title).contains("Just copied"))
        model.query = ""
        for hides in [\QuickOptions.offersCopied, \.showsRecent] {
            model.options = QuickOptions()
            model.options[keyPath: hides] = false
            model.findCopied()
            model.options.order.reverse()
            #expect(!model.sections.map(\.title).contains("Just copied"))
        }
    }

    @Test func aCopiedEventIsFilledInAndNotSaved() {
        let services = demo()
        services.calendar.move(by: 3)
        #expect(!services.perform(.eventDraft("Lunch 1pm tomorrow")), "Calendar shows it")
        #expect(services.calendar.draft?.text == "Lunch 1pm tomorrow" && services.calendar.selectedDay == services.calendar.today)
        #expect(services.calendar.parsedDraft?.title == "Lunch")
    }

    @Test func olderSearchOptionsStillLoad() throws {
        let old = try JSONDecoder().decode(QuickOptions.self, from: Data(#"{"showsRecent": false}"#.utf8))
        #expect(old.offersCopied && !old.showsRecent)
    }

    // MARK: Setups by themselves

    private func setups(_ moments: SetupMoment?...) -> PreferenceValues {
        var values = PreferenceValues()
        for (index, moment) in moments.enumerated() {
            values.addSetup(named: "\(index)")
            values.setups[index].moment = moment
        }
        values.switchTo(values.setups[0].id)
        return values
    }

    private func active(_ values: PreferenceValues) -> Int? { values.setups.firstIndex { $0.id == values.activeSetup } }

    @Test func aSetupComesAndTheOneBeforeReturns() {
        var values = setups(nil, SetupMoment(kind: .display), nil)
        let desk = values.setups[1].id
        let isSwitched1 = values.followMoment(desk)
        #expect(isSwitched1 && active(values) == 1)
        let isSwitched2 = values.followMoment(desk)
        #expect(!isSwitched2, "Once")
        values.focusMinutes = 50
        let isSwitched3 = values.followMoment(nil)
        #expect(isSwitched3 && active(values) == 0 && values.focusMinutes == 25 && values.setupVisit == nil)
        let isSwitched4 = values.followMoment(desk)
        #expect(isSwitched4 && values.focusMinutes == 50, "It remembers its own changes")
    }

    @Test func whatYouChooseStays() {
        var values = setups(nil, SetupMoment(kind: .display), nil)
        let desk = values.setups[1].id
        _ = values.followMoment(desk)
        values.switchTo(values.setups[2].id)
        let isSwitched5 = values.followMoment(desk)
        #expect(!isSwitched5 && active(values) == 2)
        let isSwitched6 = values.followMoment(nil)
        #expect(!isSwitched6 && active(values) == 2)
    }

    @Test func aSetupAlreadyInUseGivesWayToOneWithoutAMoment() {
        var values = setups(SetupMoment(kind: .display), SetupMoment(kind: .hours), nil)
        let isSwitched7 = values.followMoment(values.setups[0].id)
        #expect(!isSwitched7 && active(values) == 0)
        let isSwitched8 = values.followMoment(nil)
        #expect(isSwitched8 && active(values) == 2)
    }

    @Test func pagesInNoSetupAreNeverReplaced() {
        var values = setups(nil, SetupMoment(kind: .display))
        let desk = values.setups[1].id
        values.removeSetup(values.setups[0].id)
        values.pages = [Page(left: .notes, right: nil)]
        let pages = values.pages
        let isSwitched9 = values.followMoment(desk)
        #expect(!isSwitched9 && values.pages == pages)
        let isSwitched10 = values.followMoment(nil)
        #expect(!isSwitched10 && values.pages == pages && values.setupVisit == nil)
    }

    @Test func hoursCountOnWeekdays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let moment = SetupMoment(kind: .hours)
        func at(_ day: Int, _ hour: Int) -> Bool { moment.isNow(calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour))!, hasDisplay: true, calendar: calendar) }
        #expect(!at(11, 8) && at(11, 9) && at(11, 17) && !at(11, 18) && !at(14, 12))
    }

    /// jpy would stop at every start, before anybody can change them.
    @Test(arguments: [(18, 9), (9, 9), (-3, 4), (30, 40), (0, 99)])
    func hoursThatMakeNoSenseBecomeTheUsualOnes(from: Int, until: Int) throws {
        let moment = try JSONDecoder().decode(SetupMoment.self, from: Data(#"{"kind": "hours", "from": \#(from), "until": \#(until)}"#.utf8))
        #expect(moment == SetupMoment(kind: .hours))
        _ = moment.isNow(.now, hasDisplay: true, calendar: .current)
    }

    @Test func aDeletionTakenBackStillKnowsTheWayHome() {
        let preferences = Preferences(defaults: nil), navigation = SettingsNavigation()
        // Two without a moment, and the second one was in use.
        preferences.values = setups(nil, nil, SetupMoment(kind: .display))
        let home = preferences.values.setups[1].id, desk = preferences.values.setups[2].id
        preferences.values.switchTo(home)
        _ = preferences.values.followMoment(desk)
        navigation.perform("Deleted", on: preferences, touching: ["setups", "activeSetup", "setupVisit"].contains) { $0.removeSetup(desk) }
        _ = preferences.values.followMoment(nil)
        navigation.takeBack(on: preferences)
        _ = preferences.values.followMoment(desk)
        #expect(preferences.values.activeSetup == desk)
        _ = preferences.values.followMoment(nil)
        #expect(preferences.values.activeSetup == home)
    }

    @Test func theMomentIsKeptButNeverShared() throws {
        let defaults = MemoryDefaults(), preferences = Preferences(defaults: defaults)
        preferences.values = setups(nil, SetupMoment(kind: .hours, from: 7, until: 12))
        preferences.flush()
        #expect(Preferences(defaults: defaults).values.setups[1].moment == SetupMoment(kind: .hours, from: 7, until: 12))
        #expect(!String(decoding: SetupFile(preferences.values.setups[1]).data, as: UTF8.self).contains("moment"))
        let old = try JSONDecoder().decode(Setup.self, from: Data(#"{"id": "6A707900-0000-4000-8000-000000000009", "name": "Old", "saved": ""}"#.utf8))
        #expect(old.moment == nil)
    }

    @Test func itWatchesOnlyWhenASetupAsksAndWaitsForThePanel() async throws {
        let preferences = Preferences(defaults: nil), state = NotchState()
        preferences.values = setups(nil, nil)
        var hasDisplay: Bool? = true, said: [String] = []
        let switcher = SetupSwitcher(preferences: preferences, hasDisplay: { hasDisplay }, settling: .milliseconds(5), returning: .milliseconds(5), isBusy: { state.phase == .open }) { said.append($0.name) }
        switcher.start()
        #expect(!switcher.isWatching)
        state.phase = .open
        preferences.values.setups[1].moment = SetupMoment(kind: .display)
        try await eventually("it watches") { switcher.isWatching }
        try await Task.sleep(for: .milliseconds(60))
        #expect(active(preferences.values) == 0, "Not under the pointer")
        state.phase = .closed
        try await eventually("the setup comes") { active(preferences.values) == 1 && said == ["1"] }

        // Asleep, the Mac has no display for a moment.
        for (display, expected) in [(nil, 1), (false, 0)] as [(Bool?, Int)] {
            hasDisplay = display
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            try await Task.sleep(for: .milliseconds(150))
            try await eventually("setup \(expected)") { active(preferences.values) == expected }
        }
        preferences.values.setups[1].moment = nil
        try await eventually("it stops") { !switcher.isWatching }
    }

    /// The Mac is awake, its own display too, and the big one takes another ten seconds.
    @Test func aDisplayThatWakesSlowlySwitchesNothing() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values = setups(nil, SetupMoment(kind: .display))
        var hasDisplay = true, looks = 0, said: [String] = []
        let switcher = SetupSwitcher(preferences: preferences, hasDisplay: { looks += 1; return hasDisplay }, settling: .milliseconds(5), returning: .seconds(3600), isBusy: { false }) { said.append($0.name) }
        switcher.start()
        try await eventually("the setup comes") { said == ["1"] }
        for isThere in [false, true, false, true] {
            (hasDisplay, looks) = (isThere, 0)
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
            try await eventually("it looked") { looks > 0 }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(said == ["1"] && active(preferences.values) == 1)
    }
}
