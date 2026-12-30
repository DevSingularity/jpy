import Foundation
import Observation

@MainActor @Observable
final class WelcomeModel {
    let services: Services
    /// A second set of components with sample data, for the island in the window.
    let stage: Services
    private(set) var step: WelcomeStep
    /// Kept per need, so ticking one never half ticks another that shares a component.
    private(set) var picks: [WelcomeNeed: Set<ActivityID>] = [:]
    let login: LoginItem
    private(set) var statuses: [WelcomePermission: WelcomePermission.Status] = [:]
    private(set) var asking: WelcomePermission?
    private(set) var done: Set<WelcomeGesture>
    /// macOS never says that somebody refused Accessibility, and asking again can show nothing.
    private var askedForAccessibility = false

    @ObservationIgnored private let access: WelcomeAccess
    @ObservationIgnored private let original: WelcomeLayout

    init(services: Services, step: WelcomeStep = .hello, access: WelcomeAccess? = nil, done: Set<WelcomeGesture> = []) {
        self.services = services
        self.step = step
        self.done = done
        login = LoginItem(services.isDemo ? .sample() : .system)
        self.access = access ?? (services.isDemo ? .sample() : .live(services))
        original = WelcomeLayout(services.preferences.values)
        stage = Services(preferences: Preferences(defaults: nil), isDemo: true)
        stage.loadDemo()
        stage.state.phase = step.opensIsland ? .open : .closed
        followPreferences()
        refreshAccess()
    }

    // MARK: Steps

    func go(to step: WelcomeStep) {
        self.step = step
        stage.state.phase = step.opensIsland ? .open : .closed
        refreshAccess()
        // The last step says that copies are kept and has the switch for it.
        if step == .open { services.clipboard.isWaiting = false }
    }

    /// Closed before the last step, nobody was told that copies are kept. Only somebody who picked Clipboard wants that.
    func leave() {
        guard services.clipboard.isWaiting else { return }
        if !chosen.contains(.clipboard) { services.preferences.values.clipboardOptions.keepsHistory = false }
        services.clipboard.isWaiting = false
    }

    // MARK: Choosing

    private var chosen: [ActivityID] {
        WelcomeNeed.allCases.flatMap { need in need.components.filter { isChosen($0, for: need) } }
    }

    func isChosen(_ activity: ActivityID, for need: WelcomeNeed) -> Bool { picks[need]?.contains(activity) == true }

    /// Changes the real preferences. Taking back every choice brings back what was there.
    func set(_ activity: ActivityID, _ isOn: Bool, for need: WelcomeNeed) {
        guard isOn != isChosen(activity, for: need) else { return }
        if isOn { picks[need, default: []].insert(activity) } else { picks[need]?.remove(activity) }
        let layout = WelcomeLayout(choosing: chosen, over: services.preferences.values) ?? original
        layout.apply(to: &services.preferences.values)
        followPreferences()
        show(isOn ? activity : nil)
    }

    /// Where the other people are. nil keeps the usual big cities.
    var city: ClockPlace? { services.preferences.values.clocksOptions.places?.first }

    func setCity(_ place: ClockPlace) {
        services.preferences.values.clocksOptions.places = [place]
        followPreferences()
        show(.clocks)
    }

    /// Turns the island in the window to a component.
    private func show(_ activity: ActivityID?) {
        let pages = stage.preferences.values.pages
        let page = pages.firstIndex { $0.left == activity || $0.right == activity }
        stage.state.solo = page == nil ? activity : nil
        stage.state.pageIndex = page ?? min(stage.state.pageIndex, pages.count - 1)
    }

    func followPreferences() {
        WelcomeLayout(services.preferences.values).apply(to: &stage.preferences.values)
        stage.preferences.values.clocksOptions.places = services.preferences.values.clocksOptions.places
    }

    // MARK: Permissions

    var permissions: [WelcomePermission] { WelcomePermission.needed(by: services.preferences.values) }

    func refreshAccess() {
        let new = Dictionary(uniqueKeysWithValues: permissions.map { ($0, status(of: $0)) })
        if new != statuses { statuses = new }
    }

    private func status(of permission: WelcomePermission) -> WelcomePermission.Status {
        let status = access.status(permission)
        return permission == .accessibility && status == .notAsked && askedForAccessibility ? .denied : status
    }

    func ask(for permission: WelcomePermission) async {
        guard asking == nil else { return }
        asking = permission
        await access.request(permission)
        asking = nil
        if permission == .accessibility { askedForAccessibility = true }
        refreshAccess()
    }

    // MARK: Trying it

    func islandChanged(from old: WelcomeGesture.Snapshot, to new: WelcomeGesture.Snapshot) {
        if step == .open, let gesture = WelcomeGesture.performed(from: old, to: new) { done.insert(gesture) }
    }

    /// A right-click menu on the open island.
    func menuOpened() {
        if step == .open, services.state.phase == .open, services.state.tall == nil { done.insert(.customize) }
    }
}
