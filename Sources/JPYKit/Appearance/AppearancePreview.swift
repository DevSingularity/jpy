import SwiftUI

/// The real island with sample data, closed and open on the same display.
struct AppearancePreview: View {
    let options: AppearanceOptions
    let hasCamera: Bool

    /// Fits the narrowest settings window.
    private static let scale: CGFloat = 0.7

    private static let stage: Services = {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        services.preferences.values.pages = [Page(left: .timer, right: .weather), Page(left: .calendar, right: .tasks)]
        services.preferences.values.compactOrder = [.timer, .agents]
        (services.state.phase, services.state.openDisplay) = (.open, 1)
        return services
    }()

    private var metrics: NotchMetrics {
        NotchMetrics(notchWidth: 180, height: 32, hasNotch: hasCamera, isFloating: !hasCamera && options.outline == .floating, letters: options.letters)
    }

    var body: some View {
        VStack(spacing: 14) {
            island(display: 2, height: 40, scale: 1)
            island(display: 1, height: 216, scale: Self.scale)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
        .background { Wallpaper().clipShape(.rect(cornerRadius: 12, style: .continuous)).padding(-10) }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
        .accessibilityAddTraits(.isImage)
        .onChange(of: options, initial: true) { Self.stage.preferences.values.appearanceOptions = $1 }
    }

    private func island(display: CGDirectDisplayID, height: CGFloat, scale: CGFloat) -> some View {
        NotchRootView(services: Self.stage, place: IslandPlace(display: display, metrics: metrics))
            .frame(width: 670, height: height, alignment: .top)
            .scaleEffect(scale, anchor: .top)
            .frame(width: 670 * Self.scale, height: height * scale, alignment: .top)
    }
}

/// Something to stand on, so the shape of the island shows.
struct Wallpaper: View {
    var body: some View {
        LinearGradient(colors: [Color(hex: 0x8FA9C4), Color(hex: 0xA9A3C6)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// One finished look, drawn with a real component.
struct LookCard: View {
    let look: Look
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                VStack(spacing: 6) {
                    closed
                    ComponentPicture(activity: .timer, appearance: look.options)
                        .padding(5)
                        .background(look.options.surface.color, in: .rect(cornerRadius: 14, style: .continuous))
                        .padding([.horizontal, .bottom], 8)
                }
                .background { Wallpaper() }
                .clipShape(.rect(cornerRadius: 10, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isSelected ? Color.accentColor : .primary.opacity(0.1), lineWidth: isSelected ? 3 : 1) }
                Text(look.title).font(.callout.weight(isSelected ? .semibold : .regular))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(look.title) look")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var closed: some View {
        let isFloating = look.options.outline == .floating
        return HStack {
            Image(systemName: ActivityID.calendar.symbol).foregroundStyle(ActivityID.calendar.tint)
            Spacer()
            Text("9:41").foregroundStyle(ActivityID.calendar.tint)
        }
        .font(.islandCaption)
        .appearance(look.options, hasCamera: false)
        .environment(\.palette, look.options.closedPalette)
        .padding(.horizontal, 9)
        .frame(width: 104, height: 20)
        .background(look.options.surface.color, in: isFloating ? AnyShape(.capsule) : AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8, style: .continuous)))
        .padding(.top, isFloating ? 5 : 0)
        .frame(height: 25, alignment: .top)
    }
}
