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
            .animation(reduceMotion ? Theme.content : nil, value: isOpen)
            .appearance(services.preferences.values.appearanceOptions, hasCamera: metrics.hasNotch)
            .environment(\.colorScheme, .dark)
            .ignoresSafeArea()
            .onChange(of: layout) { place?.onLayout($1) }
    }

    private func island(_ layout: NotchLayout, isOpen: Bool) -> some View {
        let shape = NotchShape(flare: layout.flare, radius: layout.radius, isFloating: layout.isFloating), items = services.compactItems
        return ZStack(alignment: .top) {
            shape.fill(Theme.ink)
            if isOpen {
                PanelView(services: services, metrics: place?.metrics ?? services.state.metrics, openSettings: openSettings, close: close)
                    .padding(.horizontal, layout.flare)
                    .transition(.opacity)
            } else {
                closedContent(layout, items)
                    .padding(.horizontal, layout.flare)
                    .environment(\.palette, services.preferences.values.appearanceOptions.closedPalette)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .clipShape(shape)
        // Behind the island, which swallows the bubble as it opens.
        .background(alignment: .topTrailing) {
            if layout.hasBubble, items.count > 1 {
                CompactGlyph(item: items[1])
                    .environment(\.palette, services.preferences.values.appearanceOptions.closedPalette)
                    .frame(width: layout.size.height, height: layout.size.height)
                    .background(Theme.ink, in: .circle)
                    .offset(x: layout.size.height + NotchLayout.bubbleGap)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
                    // Read out with the first one.
                    .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func closedContent(_ layout: NotchLayout, _ items: [CompactItem]) -> some View {
        if let event = services.visibleHUD {
            HUDView(event: event, wing: layout.wing)
        } else if let item = items.first {
            let offer = services.offer(in: items), isCall = offer != nil && item.activity == .calendar
            ClosedItemView(item: item, layout: layout)
                .environment(\.component, item.activity)
                .modifier(ClosedButton(label: items.map { $0.spoken(isCall: isCall && $0 == item) }.joined(separator: ". "), open: open))
                .overlay(alignment: layout.isOneSided ? .leading : .trailing) {
                    if let offer {
                        OfferButton(offer: offer)
                            .environment(\.component, item.activity)
                            .frame(width: NotchLayout.joinWidth, height: layout.size.height)
                            .offset(x: layout.isOneSided ? layout.wing - NotchLayout.joinWidth : 0)
                    }
                }
        } else {
            Color.clear.modifier(ClosedButton(label: "jpy", open: open))
        }
    }
}

/// The closed island opens on a click anywhere, which VoiceOver has to be told.
private struct ClosedButton: ViewModifier {
    let label: String
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }
}

private extension CompactItem {
    func spoken(isCall: Bool) -> String {
        [activity.title, isCall ? "call" : nil, leading, text].compactMap { $0 }.joined(separator: ", ")
    }
}

/// One item beside the camera: its symbol or title on the left, its value on the right.
private struct ClosedItemView: View {
    let item: CompactItem
    let layout: NotchLayout

    var body: some View {
        HStack(spacing: 0) {
            if layout.isOneSided {
                HStack(spacing: 0) {
                    if !layout.hasJoin { glyph }
                    value.padding(.leading, layout.hasJoin ? 8 : 0)
                }
                .frame(width: layout.wing, alignment: .leading)
                Spacer(minLength: 0)
            } else {
                Group {
                    if let leading = item.leading {
                        Text(leading)
                            .font(.islandTitle)
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .padding(.leading, 8)
                    } else {
                        glyph
                    }
                }
                .frame(width: layout.wing, alignment: .leading)
                Spacer(minLength: 0)
                value
                    .padding(.trailing, layout.hasJoin ? NotchLayout.joinWidth : 8)
                    .frame(width: layout.wing, alignment: .trailing)
            }
        }
        .frame(height: layout.size.height)
    }

    private var glyph: some View { CompactGlyph(item: item).frame(width: layout.size.height, height: layout.size.height) }

    private var value: some View {
        Text(item.text)
            .font(.islandTitle)
            .foregroundStyle(item.tint)
            .lineLimit(1)
            .contentTransition(.numericText(countsDown: true))
    }
}

/// Answers over its whole frame, up to the edge of the screen.
private struct OfferButton: View {
    let offer: ClosedOffer
    @State private var hovering = false

    var body: some View {
        Button(action: offer.action) {
            Text(offer.title)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 48, height: 20)
                .background(offer.tint.opacity(hovering ? 0.85 : 1), in: .capsule)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(offer.label)
    }
}

struct CompactGlyph: View {
    let item: CompactItem

    var body: some View { picture.environment(\.component, item.activity) }

    @ViewBuilder
    private var picture: some View {
        if let progress = item.progress {
            Ring(progress: progress, tint: item.tint).frame(width: 18, height: 18)
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(item.tint)
        }
    }
}

struct PanelView: View {
    let services: Services
    let metrics: NotchMetrics
    let openSettings: (SettingsSection) -> Void
    let close: () -> Void
    /// Drawn where nobody sees it, so no component may wake up.
    var isRehearsal = false

    private var state: NotchState { services.state }

    /// The old content leaves before the new one is readable, so the two never show through each other.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.06)))

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: NotchLayout.headerHeight(metrics))
            content
                .frame(width: Theme.fullWidth, height: state.tall == nil ? Theme.contentHeight : Theme.tallContentHeight, alignment: .top)
        }
        .frame(width: Theme.panelWidth)
        .foregroundStyle(Theme.primary)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Array(services.preferences.values.pages.enumerated()), id: \.element.id) { index, page in
                    PageTab(page: page, isCompact: services.preferences.values.pages.count > 4, isSelected: state.solo == nil && state.tall == nil && page == services.currentPage) {
                        services.select(page: index)
                    }
                }
                IconButton(symbol: "plus", label: "Add from the library") { openSettings(.library) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: metrics.hasNotch ? metrics.notchWidth : 0)
            HStack(spacing: 2) {
                ForEach(services.preferences.values.pinned) { activity in
                    IconButton(symbol: activity.symbol, label: activity.title, tint: activity == state.solo ? activity.tint : Theme.secondary,
                               isSelected: activity == state.solo && state.tall == nil) {
                        state.solo = activity == state.solo && state.tall == nil ? nil : activity
                        state.tall = nil
                    }
                }
                if let activity = fullActivity {
                    IconButton(symbol: "macwindow", label: "Open \(activity.title) in a window") { openWindow(activity) }
                }
                IconButton(symbol: "gearshape.fill", label: "Settings") { openSettings(.general) }
                if let battery = services.hardware.battery {
                    BatteryRing(battery: battery)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        // Clear of the round corners at the top.
        .padding(.horizontal, Theme.margin + (metrics.isFloating ? 10 : 0))
    }

    /// The component that has the panel to itself.
    private var fullActivity: ActivityID? {
        guard state.tall == nil else { return nil }
        return state.solo ?? (services.currentPage.right == nil ? services.currentPage.left : nil)
    }

    private func openWindow(_ activity: ActivityID) {
        close()
        services.standalone.show(activity)
    }

    @ViewBuilder
    private var content: some View {
        let paster = Paster(preferences: services.preferences, dismiss: close)
        if state.tall == .quick {
            QuickView(model: services.quick, paster: paster).transition(Self.swap)
        } else if state.tall == .clipboard {
            ClipboardBrowser(model: services.clipboard, paster: paster).transition(Self.swap)
        } else if let solo = state.solo {
            host(solo, .full).id(solo).transition(Self.swap)
        } else {
            let page = services.currentPage
            HStack(spacing: Theme.gap) {
                host(page.left, page.right == nil ? .full : .half)
                if let right = page.right { host(right, .half) }
            }
            .id(page.id)
            .transition(Self.swap)
        }
    }

    private func host(_ activity: ActivityID, _ size: ActivitySize) -> some View {
        services.view(for: activity, size: size)
            .frame(width: size == .full ? Theme.fullWidth : Theme.halfWidth, height: Theme.contentHeight)
            .contextMenu {
                Button("Open in a window") { openWindow(activity) }
                Button("Customize \(activity.title)…") { openSettings(.component(activity)) }
                if ActivityID.closedChoices.contains(activity) {
                    Toggle("Show while closed", isOn: services.showsWhileClosed(activity))
                }
                if services.preferences.values.isOnPage(activity) {
                    Divider()
                    Button("Remove from jpy") { services.preferences.values.remove(activity) }
                }
            }
            .onAppear { if !isRehearsal { services.viewAppeared(activity) } }
            .onDisappear { if !isRehearsal { services.viewDisappeared(activity) } }
    }
}

private struct PageTab: View {
    let page: Page
    /// Unselected tabs shrink to one dot per page when there are many.
    let isCompact: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var activities: [ActivityID] { [page.left, page.right].compactMap { $0 } }
    private var label: String { activities.map(\.title).joined(separator: " and ") }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if isCompact, !isSelected {
                    // Up to seven of them share the room left of the camera.
                    Circle().fill(hovering ? Theme.primary : Theme.tertiary).frame(width: 6, height: 6).frame(minWidth: 16, maxWidth: 24)
                } else {
                    ForEach(activities) { activity in
                        Image(systemName: activity.symbol)
                            .symbolRenderingMode(.monochrome)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isSelected ? activity.tint : Theme.secondary)
                            .frame(width: 14)
                    }
                }
            }
            .padding(.horizontal, isCompact && !isSelected ? 0 : 6)
            .frame(height: 26)
            .background(isSelected || (hovering && !isCompact) ? Theme.raisedHover : .clear, in: .capsule)
            .contentShape([.interaction, .focusEffect], .capsule)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { hovering = $0 }
        .animation(Theme.content, value: hovering)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct BatteryRing: View {
    let battery: BatteryStatus

    private var percent: Int { Int((battery.level * 100).rounded()) }
    private var isLow: Bool { !battery.isCharging && percent <= 20 }
    private var tint: Color { battery.isCharging ? Theme.green : isLow ? Theme.red : Theme.secondary }

    var body: some View {
        Ring(progress: battery.level, tint: tint, lineWidth: 2)
            .overlay {
                Text("\(percent)")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .tracking(percent == 100 ? -0.8 : 0)
                    .foregroundStyle(tint)
            }
            .overlay(alignment: .bottomTrailing) {
                if isLow {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black, Theme.red)
                        .background(Theme.ink, in: .circle)
                        .offset(x: 4, y: 3)
                }
            }
            .frame(width: 28, height: 28)
            .padding(.leading, 4)
            .spoken("Battery", value: "\(percent) percent\(battery.isCharging ? ", charging" : isLow ? ", low" : "")")
    }
}
