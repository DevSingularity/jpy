import SwiftUI

/// Three tiles on a whole page, three rows on half of one.
struct ToolsView: View {
    let model: ToolsModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        if size == .full {
            HStack(spacing: Theme.gap) {
                Tile(glow: model.awake.session == nil ? nil : Theme.orange) { AwakeTile(awake: model.awake) }
                Tile { ColorTile(colors: model.colors, state: state) }
                Tile { MicrophoneTile(microphone: model.microphone) }
            }
        } else {
            Tile {
                VStack(spacing: 0) {
                    AwakeRow(awake: model.awake)
                    Spacer(minLength: 0)
                    ColorRow(colors: model.colors, state: state)
                    Spacer(minLength: 0)
                    MicrophoneRow(microphone: model.microphone)
                }
            }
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
