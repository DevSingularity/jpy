import SwiftUI

/// Inset surface for one activity.
struct Tile<Content: View>: View {
    var padding: CGFloat = Theme.margin
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.surface)
            .clipShape(.rect(cornerRadius: Theme.tileRadius, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).strokeBorder(Theme.rim, lineWidth: 0.5) }
    }
}

struct IslandButtonStyle: ButtonStyle {
    enum Kind { case quiet, filled }
    var kind: Kind = .quiet
    var tint: Color = Theme.primary

    func makeBody(configuration: Configuration) -> some View {
        Chrome(configuration: configuration, kind: kind, tint: tint)
    }

    private struct Chrome: View {
        let configuration: Configuration
        let kind: Kind
        let tint: Color
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.islandTitle)
                .foregroundStyle(kind == .filled ? Color.black : tint)
                .padding(.horizontal, 12)
                .frame(minWidth: 32, minHeight: 32)
                .background(background, in: .capsule)
                .contentShape([.interaction, .focusEffect], .capsule)
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : Theme.disabled)
                .onHover { hovering = $0 }
                .animation(Theme.content, value: hovering)
        }

        private var background: Color {
            switch kind {
            case .filled: tint.opacity(hovering ? 0.88 : 1)
            case .quiet: hovering ? Theme.raisedHover : Theme.raised
            }
        }
    }
}

/// For labels that draw themselves. Adds only the pressed and disabled looks.
struct BareButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : Theme.disabled)
    }
}

/// Round 28pt icon button.
struct IconButton: View {
    let symbol: String
    let label: String
    var tint: Color = Theme.secondary
    var isSelected = false
    /// Filled like a selected one, for the main action. VoiceOver does not call it selected.
    var isProminent = false
    let action: () -> Void
    @State private var hovering = false

    private var isFilled: Bool { isSelected || isProminent }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isFilled ? Color.black : (hovering ? Theme.primary : tint))
                .frame(width: 28, height: 28)
                .background(isFilled ? tint : (hovering ? Theme.raisedHover : .clear), in: .circle)
                .contentShape([.interaction, .focusEffect], .circle)
                // A checkmark would otherwise be read as "selected". Hiding it would hide the keyboard focus too.
                .accessibilityRemoveTraits(.isSelected)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { hovering = $0 }
        .animation(Theme.content, value: hovering)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Pill segmented control. The selected segment is filled.
struct Segments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var tint: Color = Theme.primary

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                let selected = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.title)
                        .font(.islandBody)
                        .lineLimit(1)
                        .foregroundStyle(selected ? Color.black : Theme.secondary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(selected ? tint : .clear, in: .capsule)
                        .contentShape([.interaction, .focusEffect], .capsule)
                }
                .buttonStyle(BareButtonStyle())
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.raised, in: .capsule)
    }
}

/// Always beside its number, so VoiceOver skips it.
struct LevelBar: View {
    let level: Double
    var tint: Color = Theme.primary
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(Theme.track)
                .overlay(alignment: .leading) {
                    Capsule().fill(Theme.lit(tint))
                        .frame(width: proxy.size.width * min(max(level, 0), 1))
                }
                .clipShape(.capsule)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct Ring: View {
    let progress: Double
    var tint: Color = Theme.primary
    var lineWidth: CGFloat = 3

    var body: some View {
        Circle().stroke(Theme.track, lineWidth: lineWidth)
            .overlay {
                Circle().trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(Theme.lit(tint), style: .init(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(lineWidth / 2)
    }
}

/// Empty, denied and failed states all look like this.
struct Notice: View {
    let symbol: String
    let title: String
    var message: String?
    var actionTitle: String?
    var action: (() -> Void)?
    /// A quieter way out beside the main one.
    var other: (title: String, action: () -> Void)?
    /// jpy may be to blame, so the title can be reported.
    var isFault = false
    @Environment(\.reportFailure) private var reportFailure

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                Text(title).font(.islandTitle).foregroundStyle(Theme.primary)
                if let message {
                    Text(message).font(.islandCaption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
            }
            .accessibilityElement(children: .combine)
            if let actionTitle, let action {
                HStack(spacing: 6) {
                    if isFault, let reportFailure { Button("Report") { reportFailure(title) }.buttonStyle(IslandButtonStyle()) }
                    if let other { Button(other.title, action: other.action).buttonStyle(IslandButtonStyle()) }
                    Button(actionTitle, action: action).buttonStyle(IslandButtonStyle(kind: .filled))
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// The top line of a tile. Its icons end on the tile's margin and every title sits at the same height.
    func tileHeader() -> some View { frame(height: 28).padding(.top, -6).padding(.trailing, -6) }

    /// Digits are equally wide, so a 1 stands further in than what is above and below it. This brings it out to the margin.
    func opticalMargin(_ number: String, size: CGFloat = 38) -> some View { offset(x: number.hasPrefix("1") ? -size * 0.065 : 0) }

    /// One line to type in, inside a tile.
    func tileField(isFocused: Bool) -> some View {
        frame(height: 32)
            .background(Theme.raised, in: .capsule(style: .circular))
            .overlay { Capsule(style: .circular).strokeBorder(isFocused ? Theme.tertiary : .clear, lineWidth: 1) }
    }
}
