import SwiftUI

/// A component's own full view on jpy's surface, with a header to pin and close it.
struct StandaloneView: View {
    let window: StandaloneWindow
    let services: Services
    var actions = Actions()

    struct Actions {
        var pin: () -> Void = {}
        var close: () -> Void = {}
        /// Closes the window, or only hands the keyboard back while pinned.
        var dismiss: () -> Void = {}
        var customize: () -> Void = {}
        var drag: () -> Void = {}
        var drop: () -> Void = {}
    }

    static let headerHeight: CGFloat = 40

    static func size(isTall: Bool) -> CGSize {
        CGSize(width: Theme.panelWidth, height: headerHeight + (isTall ? Theme.tallContentHeight : Theme.contentHeight) + Theme.margin)
    }

    private var activity: ActivityID { window.activity }
    private var size: CGSize { Self.size(isTall: window.isTall) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        VStack(spacing: 0) {
            header.frame(height: Self.headerHeight)
            content.frame(width: Theme.fullWidth, height: size.height - Self.headerHeight - Theme.margin)
            Spacer(minLength: 0)
        }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(Theme.primary)
        .background(Theme.ink)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.track, lineWidth: 0.5) }
        .contentShape(shape)
        // Buttons, sliders and lists have gestures of their own, which win over this one.
        .gesture(DragGesture(minimumDistance: 3).onChanged { _ in actions.drag() }.onEnded { _ in actions.drop() })
        .contextMenu {
            if activity == .timer { TimerMenu(model: services.timer) }
            Button("Customize \(activity.title)…", action: actions.customize)
        }
        .environment(\.colorScheme, .dark)
        .appearance(services.preferences.values.appearanceOptions, hasCamera: false)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
    }

    /// These have their name on the tile, but the clipboard's history does not.
    private var saysItsName: Bool { activity == .shelf || activity == .clipboard && !window.isTall }

    private var header: some View {
        HStack(spacing: 6) {
            if !saysItsName {
                Image(systemName: activity.symbol).symbolRenderingMode(.monochrome).font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                Text(activity.title).font(.islandBody).accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            HStack(spacing: 2) {
                IconButton(symbol: window.isPinned ? "pin.fill" : "pin", label: "Keep open", tint: window.isPinned ? Theme.primary : Theme.secondary,
                           action: actions.pin)
                    .accessibilityAddTraits(window.isPinned ? .isSelected : [])
                IconButton(symbol: "xmark", label: "Close", action: actions.close)
            }
        }
        .foregroundStyle(Theme.secondary)
        .padding(.leading, Theme.margin * 2)
        .padding(.trailing, Theme.margin)
    }

    @ViewBuilder
    private var content: some View {
        if window.isTall {
            ClipboardBrowser(model: services.clipboard, paster: Paster(preferences: services.preferences, dismiss: actions.dismiss))
        } else {
            services.view(for: activity, size: .full, state: window.state)
        }
    }
}
