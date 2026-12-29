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

struct MicrophoneTile: View {
    let microphone: Microphone

    var body: some View {
        let status = microphone.status
        ToolTile(symbol: status.symbol, title: "Microphone", isOn: status.isMuted) {
            Text(status.title).font(.islandValue)
        } controls: {
            Text(status.detail).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            MuteButton(microphone: microphone, isWide: true)
        }
    }
}

struct MicrophoneRow: View {
    let microphone: Microphone

    var body: some View {
        let status = microphone.status
        ToolRow(symbol: status.symbol, title: status.isMuted ? "Muted" : "Microphone", detail: status.detail, isOn: status.isMuted) {
            MuteButton(microphone: microphone, isWide: false)
        }
    }
}

private struct MuteButton: View {
    let microphone: Microphone
    let isWide: Bool

    var body: some View {
        let isMuted = microphone.status.isMuted
        Button(action: microphone.toggle) {
            Text(isMuted ? "Unmute" : "Mute")
                .font(.islandBody)
                .foregroundStyle(isMuted ? Color.black : Theme.primary)
                .padding(.horizontal, 12)
                .frame(maxWidth: isWide ? .infinity : nil)
                .frame(height: 28)
        }
        .buttonStyle(ChipStyle(fill: isMuted ? Theme.orange : Theme.raised, hover: isMuted ? Theme.orange.opacity(0.88) : Theme.raisedHover, radius: 14))
        .disabled(!microphone.status.canToggle)
        .opacity(microphone.status.canToggle ? 1 : 0.4)
        .help(microphone.status.detail)
        .accessibilityLabel(isMuted ? "Unmute the microphone" : "Mute the microphone")
    }
}
