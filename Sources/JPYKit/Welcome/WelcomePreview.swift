import SwiftUI

/// Any step with sample data, for rendering. It asks macOS nothing.
struct WelcomePreview: View {
    private let model: WelcomeModel

    init(step: WelcomeStep, choosing needs: [WelcomeNeed] = [.calls, .zones], city: ClockPlace? = nil, statuses: [WelcomePermission: WelcomePermission.Status] = [.calendar: .granted],
         done: Set<WelcomeGesture> = []) {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        model = WelcomeModel(services: services, step: step, access: .sample(statuses), done: done)
        if step != .hello { needs.reversed().forEach { need in need.components.reversed().forEach { model.set($0, true, for: need) } } }
        if let city { model.setCity(city) }
        model.refreshAccess()
    }

    var body: some View { WelcomeView(model: model) {} }
}
