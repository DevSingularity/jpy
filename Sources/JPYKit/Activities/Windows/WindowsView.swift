import SwiftUI

struct WindowsView: View {
    let model: WindowsModel
    let state: NotchState
    let size: ActivitySize
    @State private var hovered: WindowAction?
    @FocusState private var focused: WindowAction?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Tile {
            if model.scenes.isShown, model.scenes.isAllowed {
                ScenesPane(scenes: model.scenes, size: size)
            } else if model.hasAccess { layouts } else { permission }
        }
    }

    @ViewBuilder
    private var permission: some View {
        if AccessMemory.shared.isForgotten {
            Notice(symbol: "lock.fill", title: AppAccess.system.offTitle, message: AccessMemory.explanation,
                   actionTitle: "Open System Settings") { openURL(AccessMemory.settingsPage) }
        } else if let app = model.refusedApp {
            Notice(symbol: "lock.fill", title: "jpy may not move \(app.name)", message: "You chose which apps jpy may control. Add \(app.name) to them.",
                   actionTitle: model.hasAsked ? "Open System Settings" : "Allow access") {
                if model.hasAsked { openURL(AccessMemory.settingsPage) } else { model.requestAccess() }
            }
        } else if model.hasAsked {
            Notice(symbol: "lock.fill", title: AppAccess.system.offTitle, message: AppAccess.system.howTo,
                   actionTitle: "Open System Settings") { openURL(AccessMemory.settingsPage) }
        } else {
            firstQuestion
        }
    }

    private var firstQuestion: some View {
        Notice(symbol: ActivityID.windows.symbol, title: "Snap windows from here",
               message: "macOS asks for \(AppAccess.system.name) before an app can move windows.",
               actionTitle: "Allow access", action: model.requestAccess)
    }

    private var layouts: some View {
        let options = model.options, grid = options.grid
        return VStack(spacing: 8) {
            header.frame(height: 18)
            VStack(spacing: LayoutCell.gap) {
                ForEach(Array(grid.enumerated()), id: \.element) { index, row in
                    let cell = LayoutCell(row: index, rows: grid.count, columns: grid[0].count, size: size, aspect: model.aspect)
                    HStack(spacing: LayoutCell.gap) {
                        ForEach(row) { action in
                            LayoutButton(action: action, isCurrent: model.front?.layout == action, cell: cell, gap: options.gap, hovered: $hovered) {
                                model.perform(action)
                            }
                            .disabled(!model.isAvailable(action))
                            .focused($focused, equals: action)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .arrowKeys(through: grid.flatMap { $0 }, columns: grid[0].count, focus: $focused)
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
            IconButton(symbol: "rectangle.3.group", label: "Scenes") { model.scenes.isShown = true }.padding(.trailing, -6)
        }
    }

    private var status: String {
        if let hovered { return [hovered.title, model.options.shortcuts[hovered]?.label].compactMap { $0 }.joined(separator: "  ") }
        if let failure = model.failure { return failure.message }
        return model.front?.layout?.title ?? ""
    }
}

/// Sizes for one button, worked out from how many there are.
struct LayoutCell: Equatable {
    enum Label { case none, beside, below }

    static let gap: CGFloat = 6
    /// What the header leaves of a tile.
    private static let height = Theme.contentHeight - Theme.margin * 2 - 26

    let size: CGSize
    let diagram: CGSize
    let label: Label

    /// Three rows of small buttons need one that leads, so the first is taller.
    init(row: Int, rows: Int, columns: Int, size: ActivitySize, aspect: Double) {
        let width = (size == .full ? Theme.fullWidth : Theme.halfWidth) - Theme.margin * 2
        let leads = size == .half && rows == 3
        self.size = CGSize(width: (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns),
                           height: leads ? (row == 0 ? 42 : 24) : ((Self.height - Self.gap * CGFloat(rows - 1)) / CGFloat(rows)).rounded(.down))
        label = size == .half ? .none : rows == 3 ? .beside : .below
        let aspect = min(max(aspect, 1.3), 1.8)
        let room = switch label {
        case .none: leads ? (row == 0 ? 30 : 14) : self.size.height - 8
        case .beside: self.size.height - 14
        case .below: self.size.height - 26
        }
        // The leading diagram keeps its height, so a wide display only makes it a little narrower.
        let height = leads ? room : min(room, (self.size.width - 12) / aspect, 56).rounded(.down)
        diagram = CGSize(width: min(height * aspect, self.size.width - 6).rounded(.down), height: height)
    }
}

private struct LayoutButton: View {
    let action: WindowAction
    let isCurrent: Bool
    let cell: LayoutCell
    let gap: Int
    @Binding var hovered: WindowAction?
    let run: () -> Void

    var body: some View {
        Button(action: run) { EmptyView() }
            .buttonStyle(Style(action: action, isCurrent: isCurrent, cell: cell, gap: gap, isHovered: hovered == action))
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
        let cell: LayoutCell
        let gap: Int
        let isHovered: Bool
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.accessibilityDifferentiateWithoutColor) private var avoidsColor

        func makeBody(configuration: Configuration) -> some View {
            let isLit = isHovered && isEnabled
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            let layout = cell.label == .below ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 5))
            layout {
                WindowDiagram(action: action, size: cell.diagram,
                              fill: isCurrent ? AnyShapeStyle(Theme.lit(ActivityID.windows.tint)) : AnyShapeStyle(isLit ? Theme.primary : Theme.secondary),
                              outline: isLit ? Theme.secondary : Theme.tertiary, gap: gap)
                if cell.label != .none {
                    Text(action.shortTitle)
                        .font(.islandCaption)
                        .foregroundStyle(isLit || isCurrent ? Theme.primary : Theme.secondary)
                        .lineLimit(1)
                        .frame(maxWidth: cell.label == .beside ? .infinity : nil, alignment: .leading)
                }
            }
            .padding(.horizontal, cell.label == .beside ? 6 : 0)
            .frame(width: cell.size.width, height: cell.size.height)
            .background(configuration.isPressed ? Theme.track : isLit ? Theme.raisedHover : Theme.raised, in: shape)
            .overlay { if isCurrent, avoidsColor { shape.strokeBorder(Theme.primary, lineWidth: 1.5) } }
            .contentShape([.interaction, .focusEffect], shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : Theme.disabled)
        }
    }
}
