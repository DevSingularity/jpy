import SwiftUI

struct AwakeTile: View {
    let awake: KeepAwake

    var body: some View {
        ToolTile(symbol: "cup.and.saucer.fill", title: "Keep awake", isOn: awake.session != nil) {
            HStack(spacing: 6) {
                Text(awake.wasRefused ? "Could not start" : awake.timeLeft ?? "Off")
                    .font(.islandValue)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Theme.content, value: awake.timeLeft)
                    .help(awake.wasRefused ? "macOS did not allow it. Try again." : "")
                Spacer(minLength: 0)
                if awake.session != nil { TurnOffButton(awake: awake) }
            }
        } controls: {
            Button { awake.setKeepsDisplayOn(!awake.keepsDisplayOn) } label: {
                HStack(spacing: 6) {
                    Image(systemName: awake.keepsDisplayOn ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(awake.keepsDisplayOn ? Theme.orange : Theme.secondary)
                    Text("Display stays on").font(.islandBody).foregroundStyle(awake.keepsDisplayOn ? Theme.primary : Theme.secondary)
                }
                .padding(.horizontal, 4)
                .frame(height: 24)
            }
            .buttonStyle(ChipStyle(fill: .clear))
            .padding(.leading, -2)
            .accessibilityLabel("Keep the display on")
            .accessibilityAddTraits(awake.keepsDisplayOn ? .isSelected : [])
            SpanChips(awake: awake, width: 38).padding(.top, 6)
        }
    }
}

struct AwakeRow: View {
    let awake: KeepAwake

    var body: some View {
        ToolRow(symbol: "cup.and.saucer.fill", title: "Awake", detail: detail, isOn: awake.session != nil) {
            HStack(spacing: 4) {
                IconButton(symbol: "display", label: "Keep the display on", tint: awake.keepsDisplayOn ? Theme.orange : Theme.secondary) {
                    awake.setKeepsDisplayOn(!awake.keepsDisplayOn)
                }
                .accessibilityAddTraits(awake.keepsDisplayOn ? .isSelected : [])
                if awake.session == nil { SpanChips(awake: awake, width: 34) } else { TurnOffButton(awake: awake) }
            }
        }
    }

    private var detail: String {
        if awake.wasRefused { return "Try again" }
        guard let session = awake.session, let left = awake.timeLeft else { return "Off" }
        return session.end == nil ? "Until turned off" : "\(left) left"
    }
}

private struct TurnOffButton: View {
    let awake: KeepAwake

    var body: some View {
        Button(action: awake.turnOff) { Text("Turn off").font(.islandBody).fixedSize().padding(.horizontal, 10).frame(height: 28) }
            .buttonStyle(ChipStyle(radius: 14))
            .accessibilityLabel("Turn off keep awake")
    }
}

private struct SpanChips: View {
    let awake: KeepAwake
    let width: CGFloat

    var body: some View {
        HStack(spacing: width > 34 ? 5 : 3) {
            ForEach(KeepAwake.Span.allCases, id: \.self) { span in
                let isSelected = awake.session?.span == span
                Button { awake.turnOn(span) } label: {
                    Text(span.title).font(.islandBody).fixedSize().foregroundStyle(isSelected ? Color.black : Theme.primary).frame(width: width, height: 28)
                }
                .buttonStyle(ChipStyle(fill: isSelected ? Theme.orange : Theme.raised, hover: isSelected ? Theme.orange.opacity(0.88) : Theme.raisedHover, radius: 14))
                .help(span.spoken)
                .accessibilityLabel(span.spoken)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}
