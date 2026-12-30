import SwiftUI

/// One symbol left of the camera, the value right of it. `wing` is the space on each side.
struct HUDView: View {
    let event: HUDEvent
    let wing: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: event.symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(event.tint)
                .contentTransition(.symbolEffect(.replace))
                .padding(.leading, 12)
                .frame(width: wing, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                if let level = event.level, wing >= 64 {
                    LevelBar(level: level, tint: event.tint)
                        .frame(maxWidth: 56)
                        .accessibilityHidden(true)
                }
                Text(event.text)
                    .font(.islandTitle)
                    .foregroundStyle(event.tint)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: event.level == nil ? nil : 27, alignment: .trailing)
            }
            .padding(.trailing, wing >= 64 ? 12 : 4)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        switch event.kind {
        case .volume:
            if event.symbol == "headphones" { "Headphones \(event.text.lowercased())" }
            else if event.symbol == "speaker.slash.fill" { "Volume muted" }
            else { "Volume \(event.text) percent" }
        case .brightness:
            event.symbol == "light.max" ? "Keyboard light \(event.text) percent" : "Brightness \(event.text) percent"
        case .power:
            if event.tint == Theme.red { "Low battery, \(event.text)" }
            else if event.symbol == "bolt.fill" { "Power connected, battery \(event.text)" }
            else { "Power disconnected, battery \(event.text)" }
        }
    }
}
