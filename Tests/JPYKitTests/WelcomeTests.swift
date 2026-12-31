import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@Suite struct WelcomeTests {
    @Test func onlyNewPeopleSeeIt() {
        #expect(Welcome.isDue(hasSeen: nil, savedPreferences: nil))
        #expect(!Welcome.isDue(hasSeen: true, savedPreferences: nil))
        #expect(!Welcome.isDue(hasSeen: nil, savedPreferences: Preferences.encode(PreferenceValues())))
        // Even unreadable preferences belong to someone who was here before.
        #expect(!Welcome.isDue(hasSeen: nil, savedPreferences: Data()))
    }

    @Test func whoeverQuitsHalfwaySeesItAgain() {
        #expect(Welcome.isDue(hasSeen: false, savedPreferences: Preferences.encode(PreferenceValues())))
        #expect(Welcome.isDue(hasSeen: false, savedPreferences: nil))
    }

    @Test func theDeveloperTheCallerAndTheStudentGetTheirTools() throws {
        #expect(try layout(WelcomeNeed.code.components).pinned == [.clipboard, .windows])
        let calls = try layout(WelcomeNeed.calls.components)
        #expect(calls.pinned == [.tools, .mirror] && calls.compactOrder == [.calendar, .tools])
        let focus = try layout(WelcomeNeed.focus.components)
        #expect(focus.pages.first?.left == .timer && focus.compactOrder == [.timer, .tasks])
    }

    // MARK: Layout

    private func layout(_ chosen: [ActivityID], over values: PreferenceValues = .init()) throws -> WelcomeLayout {
        try #require(WelcomeLayout(choosing: chosen, over: values))
    }

    private func sides(_ layout: WelcomeLayout) -> [[ActivityID?]] { layout.pages.map { [$0.left, $0.right] } }

    @Test func aNeedFillsPagesHeaderAndClosedNotch() throws {
        let day = try layout(WelcomeNeed.day.components)
        #expect(sides(day) == [[.calendar, .tasks], [.weather, nil]])
        #expect(day.pinned == [])
        #expect(day.compactOrder == [.calendar, .tasks, .weather])

        let clipboard = try layout(WelcomeNeed.clipboard.components)
        #expect(sides(clipboard) == [[.shelf, .capture]])
        #expect(clipboard.pinned == [.clipboard])
        #expect(clipboard.compactOrder == [])
    }

    @Test func aLoneQuickComponentGetsThePage() throws {
        let only = try layout([.clipboard])
        #expect(sides(only) == [[.clipboard, nil]])
        #expect(only.pinned == [])
    }

    @Test func nothingChosenChangesNothing() { #expect(WelcomeLayout(choosing: [], over: .init()) == nil) }

    @Test func everySetOfNeedsFits() throws {
        for mask in 1..<(1 << WelcomeNeed.allCases.count) {
            let needs = WelcomeNeed.allCases.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
            let chosen = needs.flatMap(\.components)
            var values = PreferenceValues()
            try layout(chosen).apply(to: &values)
            #expect(values.inUse == Set(chosen))
            #expect((1...PreferenceValues.pageLimit).contains(values.pages.count))
            #expect(values.pinned.count <= 4)
            #expect(values.compactOrder.count <= PreferenceValues.closedLimit)
            #expect(values.compactOrder.allSatisfy(ActivityID.closedChoices.contains))
        }
    }

    @Test func unchangedPagesKeepTheirIdentity() throws {
        var values = PreferenceValues()
        try layout([.calendar, .tasks]).apply(to: &values)
        let more = try layout([.calendar, .tasks, .weather], over: values)
        #expect(more.pages.first?.id == values.pages.first?.id)
        #expect(more.pages.count == 2)
    }

    // MARK: Permissions

    private func values(_ chosen: [ActivityID]) throws -> PreferenceValues {
        var values = PreferenceValues()
        try layout(chosen).apply(to: &values)
        return values
    }

    @Test func asksOnlyForWhatWasChosen() throws {
        #expect(try WelcomePermission.needed(by: values([.agents, .weather])) == [])
        #expect(try WelcomePermission.needed(by: values([.calendar, .tasks])) == [.calendar, .reminders])
        #expect(try WelcomePermission.needed(by: values([.prompter, .mirror])) == [.camera])
        #expect(try WelcomePermission.needed(by: values([.windows])) == [.accessibility])

        var clipboard = try values([.clipboard])
        #expect(WelcomePermission.needed(by: clipboard) == [.accessibility])
        clipboard.pastesDirectly = false
        #expect(WelcomePermission.needed(by: clipboard) == [])
    }

    // MARK: Trying it

    @Test func readsGesturesFromTheIsland() {
        typealias Shot = WelcomeGesture.Snapshot
        let closed = Shot(isOpen: false), open = Shot(isOpen: true)
        #expect(WelcomeGesture.performed(from: closed, to: open) == .open)
        #expect(WelcomeGesture.performed(from: open, to: closed) == nil)
        #expect(WelcomeGesture.performed(from: open, to: Shot(isOpen: true, page: 1)) == .pages)
        #expect(WelcomeGesture.performed(from: closed, to: Shot(isOpen: true, tall: .quick)) == .search)
        #expect(WelcomeGesture.performed(from: open, to: Shot(isOpen: true, tall: .clipboard)) == .clipboard)
        #expect(WelcomeGesture.performed(from: Shot(isOpen: true, tall: .quick), to: closed) == nil)
        // The file opens it, so this is not opening by hand.
        let file = Shot(isOpen: true, isDropping: true)
        #expect(WelcomeGesture.performed(from: closed, to: file) == .files && WelcomeGesture.performed(from: open, to: file) == .files)
        #expect(WelcomeGesture.performed(from: file, to: open) == nil)
    }

    @Test func leavesOutGesturesThatCannotWork() {
        var values = PreferenceValues()
        #expect(WelcomeGesture.available(in: values) == WelcomeGesture.allCases)
        values.pages = [Page(left: .timer, right: nil)]
        values.quickShortcut = nil
        #expect(WelcomeGesture.available(in: values) == [.open, .files, .clipboard])
    }
}

@MainActor @Suite struct WelcomeModelTests {
    private func makeModel(_ access: WelcomeAccess? = nil) -> WelcomeModel {
        WelcomeModel(services: Services(preferences: Preferences(defaults: nil), isDemo: true), access: access)
    }

    @Test func choosingChangesTheRealPreferencesAndTheIsland() {
        let model = makeModel()
        model.set(.clocks, true, for: .zones)
        let values = model.services.preferences.values
        #expect(values.inUse == [.clocks])
        #expect(values.showsWhileClosed(.clocks))
        #expect(WelcomeLayout(model.stage.preferences.values) == WelcomeLayout(values))
        #expect(model.stage.currentPage.left == .clocks)
    }

    @Test func captureIsOfferedWithoutAskingForTheScreen() {
        let model = makeModel(.sample())
        model.set(.capture, true, for: .clipboard)
        #expect(model.permissions.isEmpty && model.asksLater)
        model.go(to: .permissions)
        let words = AccessibilityTree.read(WelcomeView(model: model) {}, size: WelcomeView.size).flatMap { [$0.label, $0.value] }
        #expect(words.contains("Nothing to allow yet") && words.contains("macOS asks when you first capture something."), "\(words)")
        model.set(.clipboard, true, for: .clipboard)
        #expect(model.permissions == [.accessibility])
    }

    @Test func theIslandTurnsToWhatWasJustPicked() {
        let model = makeModel()
        [ActivityID.calendar, .tasks, .weather].forEach { model.set($0, true, for: .day) }
        #expect(model.stage.state.pageIndex == 1)
        model.set(.clipboard, true, for: .clipboard)
        #expect(model.stage.state.solo == .clipboard)
        model.set(.clipboard, false, for: .clipboard)
        #expect(model.stage.state.solo == nil)
        #expect(model.stage.currentPage.left == .weather)
    }

    @Test func takingBackEveryChoiceRestoresTheDefaults() {
        let model = makeModel()
        let before = model.services.preferences.values
        model.set(.agents, true, for: .code)
        #expect(model.services.preferences.values != before)
        model.set(.agents, false, for: .code)
        #expect(model.services.preferences.values == before)
    }

    @Test func needsThatShareAComponentStayApart() {
        let model = makeModel()
        WelcomeNeed.code.components.forEach { model.set($0, true, for: .code) }
        #expect(!model.isChosen(.clipboard, for: .clipboard) && model.isChosen(.clipboard, for: .code))
        model.set(.clipboard, true, for: .clipboard)
        model.set(.clipboard, false, for: .code)
        #expect(model.services.preferences.values.inUse.contains(.clipboard))
        model.set(.clipboard, false, for: .clipboard)
        #expect(!model.services.preferences.values.inUse.contains(.clipboard))
    }

    @Test func theOtherCityReachesClocksAndThePreview() {
        let model = makeModel()
        model.set(.clocks, true, for: .zones)
        #expect(model.city == nil && model.services.clocks.places.count == 3)
        let place = ClockPlace(zone: "Asia/Kolkata", city: "Bengaluru")
        model.setCity(place)
        #expect(model.services.clocks.places == [place] && model.stage.clocks.places == [place])
    }

    /// What macOS has, what jpy remembers, and a Welcome that uses both.
    private func atLogin(_ login: LoginItem) -> WelcomeModel { WelcomeModel(services: Services(preferences: Preferences(defaults: nil), isDemo: true), login: login) }

    @Test func openingAtLoginIsTickedAndSetOnlyByFinishing() {
        for finishes in [true, false] {
            let model = atLogin(LoginItem(.sample()))
            WelcomeStep.allCases.forEach(model.go)
            #expect(model.opensAtLogin && !model.login.isOn)
            if finishes { #expect(model.finish()) } else { model.leave() }
            #expect(model.login.isOn == finishes)
        }
    }

    @Test func aClearedTickStaysClearedAlsoAfterQuittingHalfway() {
        let defaults = MemoryDefaults(), model = atLogin(LoginItem(.sample(), defaults: defaults))
        model.setOpensAtLogin(false)
        let again = atLogin(LoginItem(.sample(), defaults: defaults))
        #expect(!again.opensAtLogin && again.finish() && !again.login.isOn)
    }

    @Test func turningItOffInSettingsCountsToo() {
        let defaults = MemoryDefaults(), settings = LoginItem(.sample(), defaults: defaults)
        settings.set(true)
        #expect(atLogin(LoginItem(.sample(.on), defaults: defaults)).opensAtLogin)
        settings.set(false)
        #expect(!atLogin(LoginItem(.sample(), defaults: defaults)).opensAtLogin)
        // Turned off in System Settings, which jpy only sees as waiting.
        #expect(!atLogin(LoginItem(.sample(.needsApproval))).opensAtLogin)
    }

    @Test func welcomeSaysWhenMacOSRefusesAndLetsGo() {
        let model = atLogin(LoginItem(.init { .off } set: { _ in throw CocoaError(.featureUnsupported) }))
        #expect(!model.finish() && model.login.problem != nil && !model.opensAtLogin)
        #expect(model.finish())
    }

    @Test func theTickIsOnTheLastStep() {
        let model = atLogin(LoginItem(.sample()))
        model.go(to: .open)
        let ticks = AccessibilityTree.read(WelcomeView(model: model) {}, size: WelcomeView.size).filter { $0.role == "AXCheckBox" }
        #expect(ticks.first { $0.label == "Open at login" }?.value == "1", "\(ticks)")
    }

    @Test func theLoginSwitchSaysWhatWentWrong() {
        var status = LoginItem.Status.off, asked: [Bool] = []
        let blocked = LoginItem(.init { status } set: { asked.append($0); status = .needsApproval })
        #expect(asked.isEmpty)
        blocked.set(true)
        #expect(asked == [true] && blocked.isOn)
        let failing = LoginItem(.init { .off } set: { _ in throw CocoaError(.featureUnsupported) })
        failing.set(true)
        #expect(!failing.isOn && failing.problem != nil)
    }

    /// The next time the page opens, macOS still waits.
    @Test func theLoginSwitchSaysThatMacOSWaitsEveryTime() {
        var status = LoginItem.Status.needsApproval
        let item = LoginItem(.init { status } set: { status = $0 ? .needsApproval : .off })
        func said() -> [AXItem] { AccessibilityTree.read(Form { LoginToggle(item: item) }.formStyle(.grouped), size: CGSize(width: 540, height: 200)) }
        #expect(item.isOn && said().contains { ($0.label + $0.value).contains("Login Items") })
        #expect(said().contains { $0.role == "AXButton" && $0.label == "Open System Settings for Login Items" })
        item.set(false)
        #expect(status == .off && !item.isOn && !said().contains { $0.role == "AXButton" })
    }

    @Test func choicesKeepOtherPreferences() {
        let model = makeModel()
        model.set(.timer, true, for: .focus)
        model.services.preferences.values.focusMinutes = 50
        model.set(.timer, false, for: .focus)
        #expect(model.services.preferences.values.focusMinutes == 50)
    }

    @Test func asksOnlyWhenTold() async {
        var asked: [WelcomePermission] = []
        let model = makeModel(WelcomeAccess { asked.contains($0) ? .granted : .notAsked } request: { asked.append($0) })
        model.set(.calendar, true, for: .day)
        WelcomeStep.allCases.forEach(model.go)
        #expect(asked.isEmpty)
        #expect(model.statuses == [.calendar: .notAsked])
        await model.ask(for: .calendar)
        #expect(asked == [.calendar])
        #expect(model.statuses == [.calendar: .granted])
        #expect(model.asking == nil)
    }

    @Test func refusingAccessibilityLeadsToSystemSettings() async {
        let model = makeModel(WelcomeAccess { _ in .notAsked } request: { _ in })
        model.set(.windows, true, for: .code)
        model.set(.calendar, true, for: .day)
        model.go(to: .permissions)
        #expect(model.statuses == [.accessibility: .notAsked, .calendar: .notAsked])
        await model.ask(for: .accessibility)
        await model.ask(for: .calendar)
        #expect(model.statuses == [.accessibility: .denied, .calendar: .notAsked])
    }

    @Test func copiesAreKeptOnlyOnceSomebodyWasTold() {
        let model = makeModel(), clipboard = model.services.clipboard
        clipboard.isWaiting = true
        [WelcomeStep.choose, .permissions].forEach(model.go)
        #expect(clipboard.isWaiting)
        model.go(to: .open)
        model.leave()
        #expect(!clipboard.isWaiting && clipboard.options.keepsHistory)
    }

    @Test func closingEarlyKeepsNoCopiesUnlessClipboardWasPicked() {
        for picks in [false, true] {
            let model = makeModel(), clipboard = model.services.clipboard
            clipboard.isWaiting = true
            if picks { model.set(.clipboard, true, for: .clipboard) }
            model.leave()
            #expect(!clipboard.isWaiting && clipboard.options.keepsHistory == picks)
        }
    }

    @Test func gesturesCountOnlyOnTheLastStep() {
        let model = makeModel()
        model.islandChanged(from: .init(isOpen: false), to: .init(isOpen: true))
        #expect(model.done.isEmpty)
        model.go(to: .open)
        #expect(model.done.isEmpty)
        model.islandChanged(from: .init(isOpen: false), to: .init(isOpen: true))
        model.islandChanged(from: .init(isOpen: true), to: .init(isOpen: true, isDropping: true))
        #expect(model.done == [.open, .files])
    }

    @Test func theIslandOpensOnlyWhereItIsShown() {
        let model = makeModel()
        #expect(model.stage.state.phase == .open)
        model.go(to: .permissions)
        #expect(model.stage.state.phase == .closed)
        model.go(to: .choose)
        #expect(model.stage.state.phase == .open)
    }
}
