import SwiftUI

private extension Microphone.Status {
    var isMuted: Bool { if case .ready(_, true) = self { true } else { false } }
    var canToggle: Bool { if case .ready = self { true } else { false } }
    var symbol: String { isMuted || self == .none ? "mic.slash.fill" : "mic.fill" }

    var title: String {
        switch self {
        case .none: "No input"
        case .fixed: "On"
        case .ready(_, let isMuted): isMuted ? "Muted" : "On"
        }
    }

    /// Says why the button is off, when it is.
    var detail: String {
        switch self {
        case .none: "Connect a microphone"
        case .fixed(let name): "No mute on \(name)"
        case .ready(let name, _): name
        }
    }
}

private extension Microphone {
    var detail: String { refused.map { "Cannot use \($0.name)" } ?? status.detail }
}

struct MicrophoneTile: View {
    let microphone: Microphone

    var body: some View {
        let status = microphone.status
        ToolTile(symbol: status.symbol, title: "Microphone", isOn: status.isMuted) {
            Text(status.title).font(.islandValue)
        } controls: {
            Text(microphone.detail).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            HStack(spacing: 4) {
                MuteButton(microphone: microphone, isWide: true)
                MicrophoneMenu(microphone: microphone)
            }
        }
    }
}

struct MicrophoneRow: View {
    let microphone: Microphone

    var body: some View {
        let status = microphone.status
        ToolRow(symbol: status.symbol, title: status.isMuted ? "Muted" : "Microphone", detail: microphone.detail, isOn: status.isMuted) {
            HStack(spacing: 4) {
                MuteButton(microphone: microphone, isWide: false)
                MicrophoneMenu(microphone: microphone)
            }
        }
    }
}

/// Which one macOS listens to. Not there when there is nothing to choose.
private struct MicrophoneMenu: View {
    let microphone: Microphone

    var body: some View {
        if microphone.choices.count > 1 {
            Menu {
                ForEach(microphone.choices) { choice in
                    Toggle(choice.name, isOn: Binding { choice == microphone.current } set: { _ in microphone.select(choice) })
                }
            } label: {
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold)).frame(width: 28, height: 28)
            }
            .toolMenu()
            .fixedSize()
            .help("Choose a microphone")
            .accessibilityLabel("Choose a microphone")
        }
    }
}

private struct MuteButton: View {
    let microphone: Microphone
    let isWide: Bool

    var body: some View {
        let isMuted = microphone.status.isMuted
        ToolButton(title: isMuted ? "Unmute" : "Mute", isWide: isWide, isOn: isMuted) { microphone.toggle() }
            .disabled(!microphone.status.canToggle)
            .help(microphone.status.detail)
            .accessibilityLabel(isMuted ? "Unmute the microphone" : "Mute the microphone")
    }
}
