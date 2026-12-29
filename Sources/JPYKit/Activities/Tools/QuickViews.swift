import SwiftUI

struct DisksTile: View {
    let ejector: DiskEjector

    var body: some View {
        ToolTile(symbol: "eject.fill", title: "Eject disks") {
            Text(ejector.disks.isEmpty ? "None" : "\(ejector.disks.count)").font(.islandValue).contentTransition(.numericText())
        } controls: {
            Text(ejector.detail).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            EjectButton(ejector: ejector, isWide: true)
        }
    }
}

struct DisksRow: View {
    let ejector: DiskEjector

    var body: some View {
        ToolRow(symbol: "eject.fill", title: "Disks", detail: ejector.detail) { EjectButton(ejector: ejector, isWide: false) }
    }
}

private struct EjectButton: View {
    let ejector: DiskEjector
    let isWide: Bool

    var body: some View {
        ToolButton(title: ejector.disks.count > 1 ? "Eject all" : "Eject", isWide: isWide, action: ejector.ejectAll)
            .disabled(ejector.disks.isEmpty || ejector.isEjecting)
            .accessibilityLabel("Eject \(DiskEjector.names(ejector.disks))")
    }
}

struct PlainTextTile: View {
    let plain: PlainText

    var body: some View {
        ToolTile(symbol: "textformat", title: "Plain text") {
            Text(plain.result?.text ?? "Copied text").font(.islandTitle).lineLimit(1)
        } controls: {
            Text("Takes out fonts, colours and links").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            CleanButton(plain: plain, isWide: true)
        }
    }
}

struct PlainTextRow: View {
    let plain: PlainText

    var body: some View {
        ToolRow(symbol: "textformat", title: "Plain text", detail: plain.result?.text ?? "For what you copied") { CleanButton(plain: plain, isWide: false) }
    }
}

private struct CleanButton: View {
    let plain: PlainText
    let isWide: Bool

    var body: some View {
        ToolButton(title: isWide ? "Remove formatting" : "Clean", isWide: isWide, action: plain.clean)
            .help("Remove the formatting from what you copied")
            .accessibilityLabel("Remove formatting from the copied text")
    }
}

/// The one action of a simple tool.
struct ToolButton: View {
    let title: String
    let isWide: Bool
    var isOn = false
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.islandBody)
                .foregroundStyle(isOn ? Color.black : Theme.primary)
                .padding(.horizontal, 12)
                .frame(maxWidth: isWide ? .infinity : nil)
                .frame(height: 28)
        }
        .buttonStyle(ChipStyle(fill: isOn ? Theme.orange : Theme.raised, hover: isOn ? Theme.orange.opacity(0.88) : Theme.raisedHover, radius: 14))
        .opacity(isEnabled ? 1 : 0.4)
    }
}
