import SwiftUI

struct HUDPreview: View {
    let options: PreferenceValues
    @Binding var selection: String
    @State private var playback = HUDCenter()
    @State private var hasPlayed = false

    private var examples: [(id: String, event: HUDEvent)] {
        let ids: [String?] = [
            options.showsLevels && options.hudOptions.volume ? "volume" : nil,
            options.showsLevels && options.hudOptions.brightness ? "brightness" : nil,
            options.showsHUD && options.hudOptions.keyboardLight ? "keyboard-light" : nil,
            options.showsHUD && options.hudOptions.headphones ? "headphones" : nil,
            options.showsHUD && options.showsChargingHUD ? "power" : nil,
            options.showsHUD && options.hudOptions.lowBattery ? "low-battery" : nil,
        ]
        let enabled = Set(ids.compactMap { $0 })
        return HardwareMonitor.demoEvents.filter { enabled.contains($0.0) }.map { (id: $0.0, event: $0.1) }
    }

    private var selected: (id: String, event: HUDEvent)? {
        examples.first { $0.id == selection } ?? examples.first
    }

    var body: some View {
        Section("Preview") {
            if let selected {
                let event = sample(selected)
                let layout = NotchLayout.closed(.sample, items: [], hud: event), shape = NotchShape(flare: layout.flare, radius: layout.radius)
                HUDView(event: event, height: layout.size.height)
                    .padding(.horizontal, layout.flare)
                    .frame(width: 108 + layout.wing * 2, height: layout.size.height)
                    .background(Theme.ink, in: shape)
                    .clipShape(shape)
                    .opacity(!hasPlayed || playback.current != nil ? 1 : 0)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)

                Picker("Preview alert", selection: Binding { selected.id } set: {
                    selection = $0
                    hasPlayed = false
                }) {
                    ForEach(examples, id: \.id) {
                        Text(title($0.id)).tag($0.id)
                    }
                }
                .disabled(examples.count == 1)
                Button("Play preview") {
                    hasPlayed = true
                    playback.show(event, for: options.hudOptions.duration.seconds)
                }
            } else {
                Text("No alerts selected").foregroundStyle(.secondary)
            }
        }
        .onChange(of: options.hudOptions) { hasPlayed = false }
    }

    private func sample(_ selected: (id: String, event: HUDEvent)) -> HUDEvent {
        var event = options.hudOptions.style.apply(to: selected.event)
        if selected.id == "low-battery" {
            event.text = "\(Int((options.hudOptions.threshold * 100).rounded()))%"
        }
        return event
    }

    private func title(_ id: String) -> String {
        switch id {
        case "volume": "Volume"
        case "brightness": "Display brightness"
        case "keyboard-light": "Keyboard light"
        case "headphones": "Headphones"
        case "low-battery": "Low battery"
        default: "Power"
        }
    }
}
