import SwiftUI

/// Every component in one picture, to check a look by eye. Only the renderer draws it.
struct LookSheet: View {
    let services: Services

    static let size = CGSize(width: 1300, height: 1180)

    private var options: AppearanceOptions { services.preferences.values.appearanceOptions }

    private func metrics(hasCamera: Bool) -> NotchMetrics {
        NotchMetrics(notchWidth: 180, height: 32, hasNotch: hasCamera, isFloating: !hasCamera && options.outline == .floating, letters: options.letters)
    }

    var body: some View {
        VStack(spacing: 24) {
            HStack(spacing: 0) {
                ForEach([true, false], id: \.self) { hasCamera in
                    NotchRootView(services: services, place: IslandPlace(display: 1, metrics: metrics(hasCamera: hasCamera))).frame(height: 50)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(Theme.halfWidth), spacing: Theme.gap), count: 4), spacing: Theme.gap) {
                ForEach(ActivityID.library) { activity in
                    services.view(for: activity, size: .half).frame(width: Theme.halfWidth, height: Theme.contentHeight)
                }
            }
            .padding(Theme.margin)
            .foregroundStyle(Theme.primary)
            .background(Theme.ink, in: .rect(cornerRadius: Theme.panelRadius, style: .continuous))
            .appearance(options, hasCamera: false)
            .environment(\.colorScheme, .dark)
            opened
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background { Wallpaper() }
    }

    private var opened: some View {
        NotchRootView(services: services, place: IslandPlace(display: 2, metrics: metrics(hasCamera: false)))
            .frame(height: 224)
    }
}
