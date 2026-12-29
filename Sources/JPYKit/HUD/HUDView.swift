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
                if let level = event.level { LevelBar(level: level, tint: event.tint).frame(width: 56) }
                Text(event.text).font(.islandTitle).foregroundStyle(event.tint).contentTransition(.numericText())
            }
            .padding(.trailing, 12)
            .frame(width: wing, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
