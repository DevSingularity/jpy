import SwiftUI

/// Up to three tools get a tile each on a whole page. More, or half a page, turns them into rows.
struct ToolsView: View {
    let model: ToolsModel
    let state: NotchState
    let size: ActivitySize

    private var tools: [ToolsOptions.Tool] { model.options.shown }

    var body: some View {
        if model.keyboard.isLocked || model.keyboard.trouble != nil {
            Tile { KeyboardLockNotice(keyboard: model.keyboard) }
        } else if size == .half {
            column(tools.prefix(ToolsOptions.halfLimit))
        } else if tools.count > ToolsOptions.halfLimit {
            HStack(spacing: Theme.gap) {
                column(tools.prefix((tools.count + 1) / 2)).focusSection()
                column(tools.dropFirst((tools.count + 1) / 2)).focusSection()
            }
        } else {
            HStack(spacing: Theme.gap) {
                ForEach(tools) { tool in Tile { tile(tool) }.focusSection() }
            }
        }
    }

    @ViewBuilder
    private func column(_ tools: ArraySlice<ToolsOptions.Tool>) -> some View {
        Tile {
            if size == .half, tools.count == 1, let only = tools.first {
                tile(only)
            } else {
                VStack(spacing: 10) { ForEach(tools) { row($0) } }
                    .frame(maxHeight: .infinity, alignment: self.tools.count == 5 ? .top : .center)
            }
        }
    }

    @ViewBuilder
    private func tile(_ tool: ToolsOptions.Tool) -> some View {
        switch tool {
        case .awake: AwakeTile(awake: model.awake, usual: model.options.awakeSpan)
        case .color: ColorTile(colors: model.colors, state: state)
        case .microphone: MicrophoneTile(microphone: model.microphone)
        case .output: SoundOutputTile(output: model.output)
        case .disks: DisksTile(ejector: model.ejector)
        case .plainText: PlainTextTile(plain: model.plainText)
        case .darkMode: SwitchTile(model: model.darkMode, labels: .darkMode)
        case .desktopIcons: SwitchTile(model: model.desktopIcons, labels: .desktopIcons)
        case .keyboard: KeyboardLockTile(keyboard: model.keyboard)
        case .shortcut: if let shortcut = model.options.shortcut(tool) { ShortcutTile(shortcut: shortcut, model: model) }
        }
    }

    @ViewBuilder
    private func row(_ tool: ToolsOptions.Tool) -> some View {
        switch tool {
        case .awake: AwakeRow(awake: model.awake, usual: model.options.awakeSpan)
        case .color: ColorRow(colors: model.colors, state: state)
        case .microphone: MicrophoneRow(microphone: model.microphone)
        case .output: SoundOutputRow(output: model.output)
        case .disks: DisksRow(ejector: model.ejector)
        case .plainText: PlainTextRow(plain: model.plainText)
        case .darkMode: SwitchRow(model: model.darkMode, labels: .darkMode)
        case .desktopIcons: SwitchRow(model: model.desktopIcons, labels: .desktopIcons)
        case .keyboard: KeyboardLockRow(keyboard: model.keyboard)
        case .shortcut: if let shortcut = model.options.shortcut(tool) { ShortcutRow(shortcut: shortcut, model: model) }
        }
    }
}

/// Icon, title and state on the left, the action on the right.
struct ToolRow<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String
    var isOn = false
    @ViewBuilder var action: Action

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Color.black : Theme.secondary)
                .frame(width: 28, height: 28)
                .background(isOn ? Theme.orange : Theme.raised, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.islandTitle)
                Text(detail).font(.islandCaption).foregroundStyle(Theme.secondary).contentTransition(.numericText())
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            action
        }
        .frame(height: 36)
    }
}

/// Title on top, one value, then the controls at the bottom.
struct ToolTile<Value: View, Controls: View>: View {
    let symbol: String
    let title: String
    var isOn = false
    @ViewBuilder var value: Value
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(isOn ? Theme.orange : Theme.secondary).frame(width: 18)
                    .accessibilityHidden(true)
                Text(title).font(.islandTitle).foregroundStyle(Theme.secondary)
            }
            .frame(height: 18)
            value.frame(height: 32, alignment: .leading).padding(.top, 4)
            Spacer(minLength: 0)
            controls
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
