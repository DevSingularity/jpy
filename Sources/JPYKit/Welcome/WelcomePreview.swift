import SwiftUI

/// Any step with sample data, for rendering. It asks macOS nothing.
struct WelcomePreview: View {
    private let model: WelcomeModel

    init(step: WelcomeStep, choosing needs: [WelcomeNeed] = [.day, .clipboard], statuses: [WelcomePermission: WelcomePermission.Status] = [.calendar: .granted],
         done: Set<WelcomeGesture> = []) {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        model = WelcomeModel(services: services, step: step, access: .sample(statuses), done: done)
        if step != .hello { needs.flatMap(\.components).reversed().forEach { model.set($0, true) } }
        model.refreshAccess()
    }

    var body: some View { WelcomeView(model: model) {} }
}
