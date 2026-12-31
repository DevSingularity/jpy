import SwiftUI

/// One symbol left of the camera, the value right of it, in the places of a closed item.
struct HUDView: View {
    let event: HUDEvent
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(systemName: event.symbol)
                    .font(.system(size: 13, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: height, height: height)
                if let leading = event.leading { Text(leading).font(.islandTitle).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(event.tint)
            .side(.leading)
            HStack(spacing: 8) {
                if let level = event.level {
                    LevelBar(level: level, tint: event.tint)
                        .frame(width: 45)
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
            .padding(.trailing, 8)
            .side(.trailing)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        switch event.kind {
        case .volume:
            if event.symbol == "speaker.slash.fill" { "Volume muted" }
            else { "Volume \(event.text) percent" }
        case .brightness:
            "Brightness \(event.text) percent"
        case .limit, .paste:
            if event.symbol == "headphones", event.leading == nil { "Headphones \(event.text.lowercased())" }
            else if event.symbol == "light.max", event.leading == nil { "Keyboard light \(event.text) percent" }
            else { [event.leading, event.text].compactMap { $0 }.joined(separator: ". ") }
        case .power:
            if event.tint == Theme.red { "Low battery, \(event.text)" }
            else if event.symbol == "bolt.fill" { ["Power connected", event.leading?.replacing(" W", with: " watts"), "battery \(event.text)"].compactMap { $0 }.joined(separator: ", ") }
            else { "Power disconnected, battery \(event.text)" }
        }
    }
}
