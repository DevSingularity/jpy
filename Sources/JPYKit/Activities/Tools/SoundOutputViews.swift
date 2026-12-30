import SwiftUI

struct SoundOutputTile: View {
    let output: SoundOutput

    private static let lines = 3

    var body: some View {
        ToolTile(symbol: "hifispeaker.fill", title: "Sound output") {
            HStack(spacing: 6) {
                if output.current != nil, output.refused == nil { RadioMark(isOn: true) }
                Text(output.name).font(.islandTitle).lineLimit(1).truncationMode(.middle)
            }
            .help(output.name)
            .accessibilityElement(children: .combine)
        } controls: {
            let fits = output.others.count <= Self.lines
            VStack(spacing: 2) {
                ForEach(fits ? output.others : Array(output.others.prefix(Self.lines - 1))) { OutputLine(device: $0, output: output) }
                if !fits { OutputMenu(output: output, title: "All \(output.devices.count) outputs", isWide: true) }
            }
        }
    }
}

private struct RadioMark: View {
    let isOn: Bool

    var body: some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(isOn ? Theme.orange : Theme.secondary)
            .accessibilityHidden(true)
    }
}

struct SoundOutputRow: View {
    let output: SoundOutput

    var body: some View {
        ToolRow(symbol: "hifispeaker.fill", title: "Sound output", detail: output.name) {
            // With two there is nothing to choose.
            if output.others.count == 1, output.current != nil {
                ToolButton(title: "Switch", isWide: false) { output.select(output.others[0]) }
                    .help("Use \(output.others[0].name)")
                    .accessibilityLabel("Use \(output.others[0].name)")
            } else if output.devices.count > 1 {
                OutputMenu(output: output, title: "Change", isWide: false)
            }
        }
    }
}

/// Another device, one click away.
private struct OutputLine: View {
    let device: OutputDevice
    let output: SoundOutput

    var body: some View {
        Button { output.select(device) } label: {
            HStack(spacing: 6) {
                RadioMark(isOn: false)
                Text(device.name).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: 24)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 8))
        .padding(.horizontal, -6)
        .help(device.name)
        .accessibilityLabel("Play sound on \(device.name)")
    }
}

private struct OutputMenu: View {
    let output: SoundOutput
    let title: String
    let isWide: Bool

    var body: some View {
        Menu {
            ForEach(output.devices) { device in
                Toggle(device.name, isOn: Binding { device == output.current } set: { _ in output.select(device) })
            }
        } label: {
            Text(title).font(.islandBody).padding(.horizontal, 12).frame(maxWidth: isWide ? .infinity : nil).frame(height: isWide ? 24 : 28)
        }
        .toolMenu(radius: isWide ? 12 : 14)
        .accessibilityLabel("Choose where sound plays")
    }
}

extension View {
    /// A menu that looks like the other buttons of a tool.
    func toolMenu(radius: CGFloat = 14) -> some View {
        menuStyle(.button).buttonStyle(ChipStyle(radius: radius)).menuIndicator(.hidden)
    }
}
