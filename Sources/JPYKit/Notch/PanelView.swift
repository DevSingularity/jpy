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
    private var shown: (tall: NotchState.Tall?, solo: ActivityID?) { state.shown }

    @State private var lastPage: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The old content leaves before the new one is readable, so the two never lie on top of each other, and soon enough that the panel never goes black.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.04)), removal: .opacity.animation(.easeOut(duration: 0.07)))

    /// Pages lie side by side, so the next one comes a little from its own side. It is there at once: the tiles stand in the same places, and fading them looks like a blink.
    private var side: CGFloat { reduceMotion ? 0 : CGFloat((state.pageIndex - (lastPage ?? state.pageIndex)).signum()) * 12 }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: NotchLayout.headerHeight(metrics))
            content
                .frame(width: Theme.fullWidth, height: shown.tall == nil ? Theme.contentHeight : Theme.tallContentHeight, alignment: .top)
        }
        .frame(width: Theme.panelWidth)
        .foregroundStyle(Theme.primary)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(Array(services.preferences.values.pages.enumerated()), id: \.element.id) { index, page in
                    PageTab(page: page, isCompact: services.preferences.values.pages.count > 4, isSelected: shown.solo == nil && shown.tall == nil && page == services.currentPage) {
                        services.select(page: index)
                    }
                }
                IconButton(symbol: "plus", label: "Add from the library") { openSettings(.library) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: metrics.hasNotch ? metrics.notchWidth : 0)
            HStack(spacing: 2) {
                ForEach(services.preferences.values.pinned) { activity in
                    let isShown = activity == shown.solo && shown.tall == nil
                    IconButton(symbol: activity.outline, label: activity.title, tint: isShown ? activity.tint : Theme.secondary) {
                        state.solo = isShown ? nil : activity
                        state.tall = nil
                    }
                    // Marked like the page tabs, which answer the same question.
                    .background(isShown ? Theme.raisedHover : .clear, in: .circle)
                    .accessibilityAddTraits(isShown ? .isSelected : [])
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
        guard shown.tall == nil else { return nil }
        return shown.solo ?? (services.currentPage.right == nil ? services.currentPage.left : nil)
    }

    private func openWindow(_ activity: ActivityID) {
        close()
        services.standalone.show(activity)
    }

    @ViewBuilder
    private var content: some View {
        let paster = Paster(preferences: services.preferences, dismiss: close)
        if shown.tall == .quick {
            QuickView(model: services.quick, paster: paster).id(state.visit).transition(Self.swap)
        } else if shown.tall == .clipboard {
            ClipboardBrowser(model: services.clipboard, paster: paster).id(state.visit).transition(Self.swap)
        } else if let solo = shown.solo {
            host(solo, .full).id(solo).transition(Self.swap)
        } else {
            let page = services.currentPage
            // The stack stays while pages turn, and only comes and goes with Search or a single component.
            ZStack {
                HStack(spacing: Theme.gap) {
                    host(page.left, page.right == nil ? .full : .half)
                    if let right = page.right { host(right, .half) }
                }
                .modifier(SlideIn(from: side))
                .id(page.id)
                .transition(.identity)
            }
            .transition(Self.swap)
            .onChange(of: state.pageIndex, initial: true) { lastPage = state.pageIndex }
        }
    }

    private func host(_ activity: ActivityID, _ size: ActivitySize) -> some View {
        services.view(for: activity, size: size)
            .frame(width: size == .full ? Theme.fullWidth : Theme.halfWidth, height: Theme.contentHeight)
            // A script runs past its tile, and a click on the tabs is not a click on it.
            .contentShape(.interaction, .rect)
            .contextMenu {
                if activity == .timer { TimerMenu(model: services.timer) }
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

/// A transition would not do: the side is known only until the new page is there, and a transition follows what it becomes.
private struct SlideIn: ViewModifier {
    @State private var x: CGFloat

    init(from x: CGFloat) { _x = State(initialValue: x) }

    func body(content: Content) -> some View {
        content.offset(x: x).onAppear { withAnimation(.smooth(duration: 0.3)) { x = 0 } }
    }
}

extension ActivityID {
    /// As light as the other buttons of the header.
    var outline: String { symbol.replacingOccurrences(of: ".fill", with: "") }
}

private struct PageTab: View {
    let page: Page
    /// With many pages the others stack their two symbols, so each one can still be recognised.
    let isCompact: Bool
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    private var activities: [ActivityID] { [page.left, page.right].compactMap { $0 } }
    private var label: String { activities.map(\.title).joined(separator: " and ") }

    @ViewBuilder private var symbols: some View {
        if isCompact, !isSelected {
            let isPair = activities.count > 1
            VStack(spacing: 2) { ForEach(activities) { symbol($0, width: isPair ? 12 : 14, height: isPair ? 10 : 12) } }
                .frame(minWidth: 16, maxWidth: 26)
        } else {
            HStack(spacing: 3) { ForEach(activities) { symbol($0, width: 14, height: 12) } }.padding(.horizontal, 6)
        }
    }

    /// One box for all, because symbols of one font size differ by half in width.
    private func symbol(_ activity: ActivityID, width: CGFloat, height: CGFloat) -> some View {
        Image(systemName: activity.symbol)
            .resizable()
            .scaledToFit()
            .symbolRenderingMode(.monochrome)
            .fontWeight(.semibold)
            .foregroundStyle(isSelected ? activity.tint : hovering ? Theme.primary : Theme.secondary)
            .frame(width: width, height: height)
    }

    var body: some View {
        Button(action: action) {
            symbols
                .frame(minWidth: isSelected && activities.count == 1 ? 28 : nil)
                .frame(height: 28)
                .background(isSelected || hovering ? Theme.raisedHover : .clear, in: .capsule)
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
