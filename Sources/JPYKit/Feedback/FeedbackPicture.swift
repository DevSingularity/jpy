import SwiftUI

/// The open panel as this person arranged it, with sample data in every component.
@MainActor
enum FeedbackPicture {
    /// Only where things are and how they look. Everything else can name a place, a person or a command.
    static func values(like values: PreferenceValues) -> PreferenceValues {
        var sample = PreferenceValues()
        WelcomeLayout(values).apply(to: &sample)
        sample.appearanceOptions = values.appearanceOptions
        return sample
    }

    static func draw(like services: Services) async -> Data? {
        let values = services.preferences.values, stage = Services(preferences: Preferences(defaults: nil), isDemo: true)
        stage.preferences.values = Self.values(like: values)
        stage.loadDemo()
        stage.state.metrics = services.state.metrics
        stage.state.pageIndex = min(services.state.pageIndex, max(values.pages.count - 1, 0))
        stage.state.phase = .open
        let open = NotchLayout.open(services.state.metrics), size = CGSize(width: open.size.width + 40, height: open.size.height + open.lift + 20)
        return await Renderer.picture(NotchRootView(services: stage).frame(width: size.width, height: size.height, alignment: .top).background(Color(hex: 0x4A5568)), size: size)
    }
}
