import SwiftUI

struct NotchRootView: View {
    let services: Services
    var openSettings: (SettingsSection) -> Void = { _ in }
    var close: () -> Void = {}
    var open: () -> Void = {}
    /// The display this island hangs on. nil in previews, which have only one.
    var place: IslandPlace?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Springs without overshoot carry on from wherever the last one was interrupted.
    static func motion(isOpen: Bool, isCalm: Bool) -> Animation {
        isCalm ? .smooth(duration: 0.24) : .smooth(duration: isOpen ? 0.42 : 0.34)
    }

    /// Gone before what is shown while closed arrives.
    private static let panelLight = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.16)))

    /// Out before the panel can be read, and in once it has faded, so the two never show through each other.
    private static let closedContent = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.16)),
                                                                removal: .opacity.animation(.easeOut(duration: 0.06)))

    var body: some View {
        let layout = services.layout(at: place)
        let isOpen = services.isOpen(at: place), metrics = place?.metrics ?? services.state.metrics

        island(layout, isOpen: isOpen)
            .padding(.top, layout.lift)
            .offset(x: layout.shift)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(reduceMotion ? nil : Self.motion(isOpen: isOpen, isCalm: services.preferences.values.calmMotion), value: layout)
            // Reduce Motion swaps one shape for the other in a fade, and nothing travels.
            .id(reduceMotion && isOpen)
            .transition(.opacity)
            // `Theme.content` is instant then, which is right for numbers and a flash for the panel.
            .animation(reduceMotion ? .easeOut(duration: 0.18) : nil, value: isOpen)
            .appearance(services.preferences.values.appearanceOptions, hasCamera: metrics.hasNotch)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
            .onChange(of: layout) { place?.onLayout($1) }
    }

    private func island(_ layout: NotchLayout, isOpen: Bool) -> some View {
        let shape = NotchShape(flare: layout.flare, radius: layout.radius, isFloating: layout.isFloating), closed = services.whileClosed(at: place), items = closed.items,
            metrics = place?.metrics ?? services.state.metrics
        return ZStack(alignment: .top) {
            if isOpen {
                PanelView(services: services, metrics: metrics, openSettings: openSettings, close: close)
                    .padding(.horizontal, layout.flare)
                    // Grows with the shape, on the same spring. At its final size the shape would cut through it on the way.
                    .transition(reduceMotion ? .opacity : .scale(scale: (metrics.notchWidth + metrics.height * 2) / Theme.panelWidth, anchor: .top).combined(with: Self.panelLight))
            } else {
                ClosedIsland(layout: layout, content: closed, landingTop: services.isLanding(at: place) ? (metrics.hasNotch ? metrics.height : 0) : nil, open: open)
                    .padding(.horizontal, layout.flare)
                    .modifier(Stretch(width: layout.size.width))
                    .environment(\.palette, services.preferences.values.appearanceOptions.closedPalette)
                    .transition(Self.closedContent)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        // Not in the stack: what leaves a stack is drawn at the bottom of it, so the panel would vanish behind the black at once.
        .background { shape.fill(Theme.ink) }
        .clipShape(shape)
        // Behind the island, which swallows the bubble as it opens.
        .background(alignment: .topTrailing) {
            if layout.hasBubble, items.count > 1 {
                CompactGlyph(item: items[1])
                    .environment(\.palette, services.preferences.values.appearanceOptions.closedPalette)
                    .frame(width: layout.size.height, height: layout.size.height)
                    .background(Theme.ink, in: .circle)
                    .offset(x: layout.size.height + NotchLayout.bubbleGap)
                    // Black all the way, as it comes out from behind the island.
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .offset(x: -layout.size.height - NotchLayout.bubbleGap)))
                    // Read out with the first one.
                    .accessibilityHidden(true)
            }
        }
    }
}

/// As wide as the shape on every frame. SwiftUI puts a new view where it will end up, and the shape would cut it off until it gets there.
private struct Stretch: ViewModifier, Animatable {
    var width: CGFloat

    var animatableData: CGFloat {
        get { width }
        set { width = newValue }
    }

    func body(content: Content) -> some View { content.frame(width: width) }
}
