import SwiftUI

struct NotchRootView: View {
    let services: Services
    var openSettings: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var state: NotchState { services.state }

    var body: some View {
        let layout = services.layout
        let isOpen = state.phase == .open
        let shape = NotchShape(flare: layout.flare, radius: layout.radius)

        ZStack(alignment: .top) {
            shape.fill(Theme.ink)
            if isOpen {
                PanelView(services: services, openSettings: openSettings)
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
                    .transition(.scale(scale: 0.4, anchor: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(reduceMotion ? Theme.content : (isOpen ? Theme.open : Theme.close), value: layout)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func closedContent(_ layout: NotchLayout) -> some View {
        if services.preferences.values.showsHUD, let event = services.hud.current {
            HUDView(event: event, wing: layout.wing)
        } else if let item = services.compactItems.first {
            HStack(spacing: 0) {
                CompactGlyph(item: item)
                    .frame(width: layout.size.height, height: layout.size.height)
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
            .accessibilityLabel("\(item.activity.title), \(item.text)")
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
    let openSettings: () -> Void

    private var state: NotchState { services.state }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: NotchLayout.headerHeight(state.metrics))
            content
                .frame(width: Theme.fullWidth, height: Theme.contentHeight)
        }
        .frame(width: Theme.panelWidth)
        .foregroundStyle(Theme.primary)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(Array(services.preferences.values.pages.enumerated()), id: \.element.id) { index, page in
                    PageTab(page: page, isSelected: state.solo == nil && page == services.currentPage) {
                        services.select(page: index)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: state.metrics.hasNotch ? state.metrics.notchWidth : 0)
            HStack(spacing: 2) {
                ForEach(services.preferences.values.pinned) { activity in
                    IconButton(symbol: activity.symbol, label: activity.title, tint: activity == state.solo ? activity.tint : Theme.secondary,
                               isSelected: activity == state.solo) {
                        state.solo = activity == state.solo ? nil : activity
                    }
                }
                IconButton(symbol: "gearshape.fill", label: "Settings", action: openSettings)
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
        if let solo = state.solo {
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
            .onAppear { if !services.isDemo { services.model(for: activity).setVisible(true) } }
            .onDisappear { if !services.isDemo { services.model(for: activity).setVisible(false) } }
    }
}

private struct PageTab: View {
    let page: Page
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var activities: [ActivityID] { [page.left, page.right].compactMap { $0 } }
    private var label: String { activities.map(\.title).joined(separator: " and ") }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                ForEach(activities) { activity in
                    Image(systemName: activity.symbol)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? activity.tint : Theme.secondary)
                        .frame(width: 15)
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 26)
            .background(isSelected || hovering ? Theme.raisedHover : .clear, in: .capsule)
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
        return battery.level <= 0.2 ? Theme.red : Theme.primary
    }

    var body: some View {
        Ring(progress: battery.level, tint: tint, lineWidth: 2.5)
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
