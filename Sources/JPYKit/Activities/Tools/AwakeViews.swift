import SwiftUI

struct AwakeTile: View {
    let awake: KeepAwake
    let usual: KeepAwake.Span

    var body: some View {
        ToolTile(symbol: "cup.and.saucer.fill", title: "Keep awake", isOn: awake.session != nil) {
            HStack(spacing: 6) {
                Text(awake.trouble ?? awake.timeLeft ?? "Off")
                    .font(awake.trouble == nil ? .islandValue : .islandTitle)
                    .lineLimit(1)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Theme.content, value: awake.timeLeft)
                    .help(awake.wasRefused ? "macOS did not allow it. Try again." : awake.stoppedByBattery ? "Below the level set in settings" : "")
                Spacer(minLength: 0)
                AwakeSwitch(awake: awake, usual: usual)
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
            .padding(.leading, -4)
            .accessibilityLabel("Keep the display on")
            .accessibilityAddTraits(awake.keepsDisplayOn ? .isSelected : [])
            SpanChips(awake: awake, usual: usual, width: 38).padding(.top, 6)
        }
    }
}

struct AwakeRow: View {
    let awake: KeepAwake
    let usual: KeepAwake.Span

    var body: some View {
        ToolRow(symbol: "cup.and.saucer.fill", title: "Awake", detail: detail, isOn: awake.session != nil) {
            HStack(spacing: 4) {
                // Gives its place to the reason when keep awake could not stay on.
                if awake.trouble == nil {
                    IconButton(symbol: "display", label: "Keep the display on", tint: awake.keepsDisplayOn ? Theme.orange : Theme.secondary) {
                        awake.setKeepsDisplayOn(!awake.keepsDisplayOn)
                    }
                    .accessibilityAddTraits(awake.keepsDisplayOn ? .isSelected : [])
                }
                if awake.session == nil { SpanChips(awake: awake, usual: usual, width: 34) } else { AwakeSwitch(awake: awake, usual: usual) }
            }
        }
    }

    private var detail: String {
        if let trouble = awake.trouble { return trouble }
        guard let session = awake.session, let left = awake.timeLeft else { return "Off" }
        return session.end == nil ? "Until turned off" : "\(left) left"
    }
}

/// Turns it off, or on for the usual length.
private struct AwakeSwitch: View {
    let awake: KeepAwake
    let usual: KeepAwake.Span

    private var isOn: Bool { awake.session != nil }

    var body: some View {
        Button { isOn ? awake.turnOff() : awake.turnOn(usual) } label: { Text(isOn ? "Turn off" : "Turn on").font(.islandBody).fixedSize().padding(.horizontal, 10).frame(height: 28) }
            .buttonStyle(ChipStyle(radius: 14))
            .help(isOn ? "" : usual.spoken)
            .accessibilityLabel(isOn ? "Turn off keep awake" : "Keep awake, \(usual.spoken.lowercased())")
    }
}

private struct SpanChips: View {
    let awake: KeepAwake
    let usual: KeepAwake.Span
    let width: CGFloat

    var body: some View {
        HStack(spacing: width > 34 ? 5 : 3) {
            ForEach(KeepAwake.Span.allCases, id: \.self) { span in
                let isSelected = awake.session?.span == span
                Button { awake.turnOn(span) } label: {
                    Text(span.title).font(.islandBody).fixedSize().foregroundStyle(isSelected ? Color.black : Theme.primary).frame(width: width, height: 28)
                }
                .buttonStyle(ChipStyle(fill: isSelected ? Theme.orange : Theme.raised, hover: isSelected ? Theme.orange.opacity(0.88) : Theme.raisedHover, radius: 14))
                .overlay { if span == usual, awake.session == nil { Capsule(style: .circular).strokeBorder(Theme.secondary, lineWidth: 1).allowsHitTesting(false) } }
                .help(span.spoken)
                .accessibilityLabel(span.spoken)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}
