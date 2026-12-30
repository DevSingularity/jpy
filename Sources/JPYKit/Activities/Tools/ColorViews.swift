import SwiftUI

struct ColorTile: View {
    let colors: ColorPicker
    let state: NotchState

    var body: some View {
        ToolTile(symbol: "eyedropper", title: "Pick a colour", isOn: colors.isPicking) {
            if let latest = colors.latest {
                Button { colors.copy(latest) } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous).fill(latest.color).frame(width: 26, height: 26)
                        Text(colors.copied == nil ? latest.summary(in: colors.saved.format) : "Copied")
                            .font(.islandTitle)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.trailing, 6)
                    .frame(height: 30)
                }
                .buttonStyle(ChipStyle(fill: .clear, radius: 9))
                .help("Copy \(latest.text(in: colors.saved.format))")
                .accessibilityLabel("Copy \(latest.text(in: colors.saved.format))")
            } else {
                Text("Nothing yet").font(.islandBody).foregroundStyle(Theme.secondary)
            }
        } controls: {
            if let contrast = colors.contrast { ContrastLine(text: colors.saved.colors[0], back: colors.saved.colors[1], grade: contrast) }
            if !colors.saved.colors.isEmpty { Swatches(colors: colors, count: ColorPicker.limit, side: 22).frame(height: 24) }
            HStack(spacing: 6) {
                PickButton(colors: colors, state: state)
                Spacer(minLength: 0)
                FormatChip(colors: colors)
            }
            .padding(.top, 4)
        }
    }
}

/// The last colour written on the one before.
private struct ContrastLine: View {
    let text: PickedColor
    let back: PickedColor
    let grade: ContrastGrade

    var body: some View {
        HStack(spacing: 6) {
            Text("Aa")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(text.color)
                .frame(width: 26, height: 16)
                .background(back.color, in: .rect(cornerRadius: 5))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.track, lineWidth: 1) }
            Text("\(grade.number) · \(grade.verdict)").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .padding(.bottom, 2)
        .help("Contrast between the last two colours. Text needs 4.5, large text 3.")
        .spoken("Contrast of the last two colours", value: "\(grade.number), \(grade.verdict)")
    }
}

struct ColorRow: View {
    let colors: ColorPicker
    let state: NotchState

    var body: some View {
        ToolRow(symbol: "eyedropper", title: "Colour", detail: detail, isOn: colors.isPicking) {
            HStack(spacing: 6) {
                Swatches(colors: colors, count: 3, side: 20)
                PickButton(colors: colors, state: state)
            }
        }
    }

    private var detail: String {
        if colors.copied != nil { return "Copied" }
        return colors.latest?.summary(in: colors.saved.format) ?? "Nothing yet"
    }
}

private struct PickButton: View {
    let colors: ColorPicker
    let state: NotchState

    var body: some View {
        Button { colors.pick(holding: state) } label: {
            Text(colors.isPicking ? "Picking" : "Pick").font(.islandBody).fixedSize().padding(.horizontal, 12).frame(height: 28)
        }
        .buttonStyle(ChipStyle(radius: 14))
        .disabled(colors.isPicking)
        .accessibilityLabel("Pick a colour from the screen")
    }
}

private struct FormatChip: View {
    let colors: ColorPicker

    var body: some View {
        Button(action: colors.nextFormat) {
            HStack(spacing: 4) {
                Text(colors.saved.format.rawValue).font(.islandBody)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
            }
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .buttonStyle(ChipStyle(radius: 14))
        .help("Change the format")
        .accessibilityLabel("Colour format")
        .accessibilityValue(colors.saved.format.rawValue)
    }
}

private struct Swatches: View {
    let colors: ColorPicker
    let count: Int
    let side: CGFloat

    var body: some View {
        HStack(spacing: side - 19) {
            ForEach(colors.saved.colors.prefix(count), id: \.self) { color in
                Swatch(color: color, name: color.text(in: colors.saved.format), isCopied: colors.copied == color, side: side) { colors.copy(color) }
            }
        }
    }
}

private struct Swatch: View {
    let color: PickedColor
    let name: String
    let isCopied: Bool
    let side: CGFloat
    let action: () -> Void
    @State private var isHovering = false

    /// Keeps the tick readable on any colour.
    private var tick: Color { 0.299 * color.red + 0.587 * color.green + 0.114 * color.blue > 0.55 ? .black : .white }

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color.color)
                // Dark colours would vanish into the tile.
                .strokeBorder(isHovering ? Theme.primary : Theme.track, lineWidth: isHovering ? 2 : 1)
                .overlay {
                    if isCopied { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(tick) }
                }
                .frame(width: side, height: side)
                .frame(width: 24, height: 24)
                .contentShape(.interaction, .rect)
                .contentShape(.focusEffect, .circle)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { isHovering = $0 }
        .help("Copy \(name)")
        .accessibilityLabel("Copy \(name)")
    }
}
