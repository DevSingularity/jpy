import SwiftUI

struct WindowsView: View {
    let model: WindowsModel
    let state: NotchState
    let size: ActivitySize
    @State private var hovered: WindowAction?

    var body: some View {
        Tile {
            if model.hasAccess { layouts } else { permission }
        }
    }

    private var permission: some View {
        Notice(symbol: ActivityID.windows.symbol, title: "Snap windows from here",
               message: "macOS asks for Accessibility before an app can move windows.",
               actionTitle: "Allow access", action: model.requestAccess)
    }

    private var layouts: some View {
        VStack(spacing: 8) {
            header.frame(height: 18)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(0..<3) { row in
                    GridRow {
                        ForEach(WindowAction.allCases[row * 5..<row * 5 + 5]) { action in
                            LayoutButton(action: action, isCurrent: model.front?.layout == action, showsTitle: size == .full, aspect: model.aspect,
                                         hovered: $hovered) { model.perform(action) }
                                .disabled(!model.isAvailable(action))
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            if let path = model.target?.path {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 18, height: 18).accessibilityHidden(true)
            }
            Text(model.target?.name ?? "No window in front").font(.islandTitle).lineLimit(1)
            Spacer(minLength: 8)
            Text(status)
                .font(.islandCaption)
                .foregroundStyle(model.failure != nil && hovered == nil ? Theme.orange : Theme.secondary)
                .lineLimit(1)
                .layoutPriority(1)
        }
    }

    private var status: String {
        if let hovered { return hovered.title }
        if let failure = model.failure { return failure.message }
        return model.front?.layout?.title ?? ""
    }
}

private struct LayoutButton: View {
    let action: WindowAction
    let isCurrent: Bool
    let showsTitle: Bool
    let aspect: Double
    @Binding var hovered: WindowAction?
    let run: () -> Void

    var body: some View {
        Button(action: run) { EmptyView() }
            .buttonStyle(Style(action: action, isCurrent: isCurrent, showsTitle: showsTitle, aspect: aspect, isHovered: hovered == action))
            .onHover { inside in
                if inside { hovered = action } else if hovered == action { hovered = nil }
            }
            .help(action.title)
            .accessibilityLabel(action.title)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    private struct Style: ButtonStyle {
        let action: WindowAction
        let isCurrent: Bool
        let showsTitle: Bool
        let aspect: Double
        let isHovered: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused

        func makeBody(configuration: Configuration) -> some View {
            let isLit = isHovered && isEnabled
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let height: CGFloat = showsTitle ? 16 : 22
            HStack(spacing: 5) {
                WindowDiagram(action: action, size: CGSize(width: (height * min(max(aspect, 1.3), 1.8)).rounded(), height: height),
                              fill: isCurrent ? AnyShapeStyle(Theme.lit(ActivityID.windows.tint)) : AnyShapeStyle(isLit ? Theme.primary : Theme.secondary),
                              outline: isLit ? Theme.secondary : Theme.tertiary)
                if showsTitle {
                    Text(action.title).font(.islandCaption).foregroundStyle(isLit || isCurrent ? Theme.primary : Theme.secondary).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, showsTitle ? 6 : 0)
            .frame(maxWidth: .infinity, minHeight: 30, maxHeight: 30)
            .background(configuration.isPressed ? Theme.track : isLit ? Theme.raisedHover : Theme.raised, in: shape)
            .overlay { if isFocused { shape.strokeBorder(Theme.primary, lineWidth: 1.5) } }
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
        }
    }
}
