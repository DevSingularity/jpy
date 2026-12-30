import SwiftUI

/// What the island shows while closed: a notice, the first item, or nothing.
struct ClosedIsland: View {
    let services: Services
    let layout: NotchLayout
    let items: [CompactItem]
    let open: () -> Void

    var body: some View {
        if let event = services.visibleHUD {
            HUDView(event: event, wing: layout.wing)
        } else if let item = items.first {
            let offer = services.offer(in: items), isCall = offer != nil && item.activity == .calendar
            ClosedItemView(item: item, layout: layout)
                .environment(\.component, item.activity)
                .modifier(ClosedButton(label: items.map { $0.spoken(isCall: isCall && $0 == item) }.joined(separator: ". "), open: open))
                .overlay(alignment: layout.isOneSided ? .leading : .trailing) {
                    if let offer {
                        OfferButton(offer: offer)
                            .environment(\.component, item.activity)
                            .frame(width: NotchLayout.joinWidth, height: layout.size.height)
                            .offset(x: layout.isOneSided ? layout.wing - NotchLayout.joinWidth : 0)
                    }
                }
        } else {
            Color.clear.modifier(ClosedButton(label: "jpy", open: open))
        }
    }
}

/// The closed island opens on a click anywhere, which VoiceOver has to be told.
private struct ClosedButton: ViewModifier {
    let label: String
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open() }
    }
}

private extension CompactItem {
    func spoken(isCall: Bool) -> String {
        [activity.title, isCall ? "call" : nil, leading, text].compactMap { $0 }.joined(separator: ", ")
    }
}

/// One item beside the camera: its symbol or title on the left, its value on the right.
private struct ClosedItemView: View {
    let item: CompactItem
    let layout: NotchLayout

    var body: some View {
        HStack(spacing: 0) {
            if layout.isOneSided {
                HStack(spacing: 0) {
                    if !layout.hasJoin { glyph }
                    value.padding(.leading, layout.hasJoin ? 8 : 0)
                }
                .frame(width: layout.wing, alignment: .leading)
                Spacer(minLength: 0)
            } else {
                Group {
                    if let leading = item.leading {
                        Text(leading)
                            .font(.islandTitle)
                            .foregroundStyle(Theme.primary)
                            .lineLimit(1)
                            .contentTransition(.numericText())
                            .padding(.leading, 8)
                    } else {
                        glyph
                    }
                }
                .frame(width: layout.wing, alignment: .leading)
                Spacer(minLength: 0)
                value
                    .padding(.trailing, layout.hasJoin ? NotchLayout.joinWidth : 8)
                    .frame(width: layout.wing, alignment: .trailing)
            }
        }
        .frame(height: layout.size.height)
    }

    private var glyph: some View { CompactGlyph(item: item).frame(width: layout.size.height, height: layout.size.height) }

    private var value: some View {
        Text(item.text)
            .font(.islandTitle)
            .foregroundStyle(item.tint)
            .lineLimit(1)
            .contentTransition(.numericText(countsDown: true))
    }
}

/// Answers over its whole frame, up to the edge of the screen.
private struct OfferButton: View {
    let offer: ClosedOffer
    @State private var hovering = false

    var body: some View {
        Button(action: offer.action) {
            Text(offer.title)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .frame(width: 48, height: 20)
                .background(offer.tint.opacity(hovering ? 0.85 : 1), in: .capsule)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.rect)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { hovering = $0 }
        .accessibilityLabel(offer.label)
    }
}

struct CompactGlyph: View {
    let item: CompactItem

    var body: some View { picture.environment(\.component, item.activity) }

    @ViewBuilder
    private var picture: some View {
        if let progress = item.progress {
            Ring(progress: progress, tint: item.tint).frame(width: 18, height: 18)
        } else {
            Image(systemName: item.symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(item.tint)
        }
    }
}
