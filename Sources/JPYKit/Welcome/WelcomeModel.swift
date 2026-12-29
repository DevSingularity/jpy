import Foundation
import Observation

@MainActor @Observable
final class WelcomeModel {
    let services: Services
    /// A second set of components with sample data, for the island in the window.
    let stage: Services
    private(set) var step: WelcomeStep
    private(set) var chosen: Set<ActivityID> = []
    private(set) var statuses: [WelcomePermission: WelcomePermission.Status] = [:]
    private(set) var asking: WelcomePermission?
    private(set) var done: Set<WelcomeGesture>

    @ObservationIgnored private let access: WelcomeAccess
    @ObservationIgnored private let original: WelcomeLayout

    init(services: Services, step: WelcomeStep = .hello, access: WelcomeAccess? = nil, done: Set<WelcomeGesture> = []) {
        self.services = services
        self.step = step
        self.done = done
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
    }

    // MARK: Choosing

    func isChosen(_ activity: ActivityID) -> Bool { chosen.contains(activity) }

    /// Changes the real preferences. Taking back every choice brings back what was there.
    func set(_ activity: ActivityID, _ isOn: Bool) {
        guard isOn != chosen.contains(activity) else { return }
        if isOn { chosen.insert(activity) } else { chosen.remove(activity) }
        let layout = WelcomeLayout(choosing: chosen, over: services.preferences.values) ?? original
        layout.apply(to: &services.preferences.values)
        followPreferences()
        show(isOn ? activity : nil)
    }

    /// Turns the island in the window to a component.
    private func show(_ activity: ActivityID?) {
        let pages = stage.preferences.values.pages
        let page = pages.firstIndex { $0.left == activity || $0.right == activity }
        stage.state.solo = page == nil ? activity : nil
        stage.state.pageIndex = page ?? min(stage.state.pageIndex, pages.count - 1)
    }

    func followPreferences() { WelcomeLayout(services.preferences.values).apply(to: &stage.preferences.values) }

    // MARK: Permissions

    var permissions: [WelcomePermission] { WelcomePermission.needed(by: services.preferences.values) }

    func refreshAccess() {
        let new = Dictionary(uniqueKeysWithValues: permissions.map { ($0, access.status($0)) })
        if new != statuses { statuses = new }
    }

    func ask(for permission: WelcomePermission) async {
        guard asking == nil else { return }
        asking = permission
        await access.request(permission)
        asking = nil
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
