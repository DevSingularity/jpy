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
                    .help(awake.wasRefused ? "macOS did not allow it. Try again." : awake.stoppedByBattery ? "Below the battery level set in Settings" : "")
                Spacer(minLength: 0)
                AwakeSwitch(awake: awake, usual: usual)
            }
        } controls: {
            if let ending = awake.ending {
                Text(ending).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 4)
            }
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
            HStack(spacing: 3) {
                SpanChips(awake: awake, usual: usual)
                EndingMenu(awake: awake, offersDisplay: false)
            }
            .padding(.top, 6)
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
                if awake.trouble == nil, awake.session != nil {
                    IconButton(symbol: "display", label: "Keep the display on", tint: awake.keepsDisplayOn ? Theme.orange : Theme.secondary) {
                        awake.setKeepsDisplayOn(!awake.keepsDisplayOn)
                    }
                    .accessibilityAddTraits(awake.keepsDisplayOn ? .isSelected : [])
                }
                if awake.session == nil {
                    SpanChips(awake: awake, usual: usual)
                    if awake.trouble == nil { EndingMenu(awake: awake, offersDisplay: true) }
                } else { AwakeSwitch(awake: awake, usual: usual) }
            }
        }
    }

    private var detail: String {
        if let trouble = awake.trouble { return trouble }
        guard let session = awake.session, let left = awake.timeLeft else { return "Off" }
        if let ending = awake.ending { return ending }
        return session.end == nil ? "Until turned off" : "\(left) left"
    }
}

/// Keeps awake until a time, or for as long as something else goes on.
private struct EndingMenu: View {
    let awake: KeepAwake
    let offersDisplay: Bool

    var body: some View {
        let isOn = awake.ending != nil
        Menu {
            Menu("Until") {
                ForEach(KeepAwake.hours(after: Date()), id: \.self) { hour in
                    Toggle(KeepAwake.time(hour), isOn: Binding { awake.session?.end == hour } set: { $0 ? awake.turnOn(until: hour) : awake.turnOff() })
                }
            }
            if awake.isPluggedIn { choice(.plugged) }
            Section("While an app runs") { ForEach(awake.apps) { choice(.app($0)) } }
            if offersDisplay {
                Divider()
                Toggle("Keep the display on", isOn: Binding { awake.keepsDisplayOn } set: { awake.setKeepsDisplayOn($0) })
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .bold)).foregroundStyle(isOn ? Color.black : Theme.primary).frame(width: 28, height: 28)
        }
        .menuStyle(.button)
        .buttonStyle(ChipStyle(fill: isOn ? Theme.orange : Theme.raised, hover: isOn ? Theme.orange.opacity(0.88) : Theme.raisedHover, radius: 14))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Until a time, until an app quits or until the Mac is unplugged")
        .accessibilityLabel("Keep awake until a time, or while something runs")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func choice(_ reason: KeepAwake.Reason) -> some View {
        let isChosen = awake.session?.reason == reason
        let title = if case .app(let app) = reason { app.name } else { reason.text }
        return Toggle(title, isOn: Binding { isChosen } set: { _ in isChosen ? awake.turnOff() : awake.turnOn(while: reason) })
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

    var body: some View {
        HStack(spacing: 3) {
            ForEach(KeepAwake.Span.allCases, id: \.self) { span in
                let isSelected = awake.session?.span == span
                Button { awake.turnOn(span) } label: {
                    Text(span.title).font(.islandBody).fixedSize().foregroundStyle(isSelected ? Color.black : Theme.primary).padding(.horizontal, 7).frame(minWidth: 28).fixedSize().frame(height: 28)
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
