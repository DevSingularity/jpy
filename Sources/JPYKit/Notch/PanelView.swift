import SwiftUI

/// The open panel: tabs and buttons on top, one page below.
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
                    IconButton(symbol: activity.outline, label: activity.title, tint: activity == state.solo ? activity.tint : Theme.secondary,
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
            // A script runs past its tile, and a click on the tabs is not a click on it.
            .contentShape(.interaction, .rect)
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

extension ActivityID {
    /// As light as the other buttons of the header.
    var outline: String { symbol.replacingOccurrences(of: ".fill", with: "") }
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
                        // One box for all, because symbols of one font size differ by half in width.
                        Image(systemName: activity.symbol)
                            .resizable()
                            .scaledToFit()
                            .symbolRenderingMode(.monochrome)
                            .fontWeight(.semibold)
                            .foregroundStyle(isSelected ? activity.tint : Theme.secondary)
                            .frame(width: 14, height: 12)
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
