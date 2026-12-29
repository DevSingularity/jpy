import SwiftUI

struct NotchRootView: View {
    let services: Services
    var openSettings: (SettingsSection) -> Void = { _ in }
    var close: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: NotchState { services.state }

    private func motion(isOpen: Bool) -> Animation? {
        if reduceMotion { return nil }
        if services.preferences.values.calmMotion { return Theme.calm }
        return isOpen ? Theme.open : Theme.close
    }

    var body: some View {
        let layout = services.layout
        let isOpen = state.phase == .open
        let shape = NotchShape(flare: layout.flare, radius: layout.radius)

        ZStack(alignment: .top) {
            shape.fill(Theme.ink)
            if isOpen {
                PanelView(services: services, openSettings: openSettings, close: close)
                    .padding(.horizontal, layout.flare)
                    .transition(.opacity)
            } else {
                closedContent(layout)
                    .padding(.horizontal, layout.flare)
                    .transition(.opacity)
            }
        }
        .frame(width: layout.size.width, height: layout.size.height, alignment: .top)
        .clipShape(shape)
        .overlay(alignment: .topTrailing) {
            if layout.hasBubble, services.compactItems.count > 1 {
                CompactGlyph(item: services.compactItems[1])
                    .frame(width: layout.size.height, height: layout.size.height)
                    .background(Theme.ink, in: .circle)
                    .offset(x: layout.size.height + NotchLayout.bubbleGap)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(services.compactItems[1].activity.title), \(services.compactItems[1].text)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(motion(isOpen: isOpen), value: layout)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func closedContent(_ layout: NotchLayout) -> some View {
        if let event = services.visibleHUD {
            HUDView(event: event, wing: layout.wing)
        } else if let item = services.compactItems.first {
            HStack(spacing: 0) {
                Group {
                    if let leading = item.leading {
                        Text(leading)
                            .font(.islandTitle)
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .padding(.leading, 8)
                    } else {
                        CompactGlyph(item: item).frame(width: layout.size.height, height: layout.size.height)
                    }
                }
                .frame(width: layout.wing, alignment: .leading)
                Spacer(minLength: 0)
                Text(item.text)
                    .font(.islandTitle)
                    .foregroundStyle(item.tint)
                    .lineLimit(1)
                    .contentTransition(.numericText(countsDown: true))
                    .padding(.trailing, 8)
                    .frame(width: layout.wing, alignment: .trailing)
            }
            .frame(height: layout.size.height)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(item.activity.title), \(item.leading.map { "\($0), " } ?? "")\(item.text)")
        }
    }
}

struct CompactGlyph: View {
    let item: CompactItem

    var body: some View {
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
    let openSettings: (SettingsSection) -> Void
    let close: () -> Void

    private var state: NotchState { services.state }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: NotchLayout.headerHeight(state.metrics))
            content
                .frame(width: Theme.fullWidth, height: state.tall == nil ? Theme.contentHeight : Theme.tallContentHeight)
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
            Color.clear.frame(width: state.metrics.hasNotch ? state.metrics.notchWidth : 0)
            HStack(spacing: 2) {
                ForEach(services.preferences.values.pinned) { activity in
                    IconButton(symbol: activity.symbol, label: activity.title, tint: activity == state.solo ? activity.tint : Theme.secondary,
                               isSelected: activity == state.solo && state.tall == nil) {
                        state.solo = activity == state.solo && state.tall == nil ? nil : activity
                        state.tall = nil
                    }
                }
                IconButton(symbol: "gearshape.fill", label: "Settings") { openSettings(.general) }
                if let battery = services.hardware.battery {
                    BatteryRing(battery: battery)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, Theme.margin)
    }

    @ViewBuilder
    private var content: some View {
        let paster = Paster(preferences: services.preferences, dismiss: close)
        if state.tall == .quick {
            QuickView(model: services.quick, paster: paster)
        } else if state.tall == .clipboard {
            ClipboardBrowser(model: services.clipboard, paster: paster)
        } else if let solo = state.solo {
            host(solo, .full).id(solo).transition(.opacity)
        } else {
            let page = services.currentPage
            HStack(spacing: Theme.gap) {
                host(page.left, page.right == nil ? .full : .half)
                if let right = page.right { host(right, .half) }
            }
            .id(page.id)
            .transition(.opacity)
        }
    }

    private func host(_ activity: ActivityID, _ size: ActivitySize) -> some View {
        services.view(for: activity, size: size)
            .frame(width: size == .full ? Theme.fullWidth : Theme.halfWidth, height: Theme.contentHeight)
            .contextMenu {
                Button("Customize \(activity.title)…") { openSettings(.component(activity)) }
                if ActivityID.closedChoices.contains(activity) {
                    Toggle("Show while closed", isOn: services.showsWhileClosed(activity))
                }
                if services.preferences.values.isOnPage(activity) {
                    Divider()
                    Button("Remove from jpy") { services.preferences.values.remove(activity) }
                }
            }
            .onAppear { services.viewAppeared(activity) }
            .onDisappear { services.viewDisappeared(activity) }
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
                    Circle().fill(hovering ? Theme.primary : Theme.tertiary).frame(width: 6, height: 6)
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
            .padding(.horizontal, isCompact && !isSelected ? 5 : 6)
            .frame(height: 26)
            .background(isSelected || (hovering && !isCompact) ? Theme.raisedHover : .clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Theme.content, value: hovering)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct BatteryRing: View {
    let battery: BatteryStatus

    private var tint: Color {
        if battery.isCharging { return Theme.green }
        return battery.level <= 0.2 ? Theme.red : Theme.secondary
    }

    var body: some View {
        Ring(progress: battery.level, tint: tint, lineWidth: 2)
            .overlay {
                Text("\(Int((battery.level * 100).rounded()))")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
            }
            .frame(width: 26, height: 26)
            .padding(.leading, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery \(Int((battery.level * 100).rounded())) percent\(battery.isCharging ? ", charging" : "")")
    }
}
