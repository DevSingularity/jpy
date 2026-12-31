import SwiftUI

/// What the island shows while closed: a notice, the first item, or nothing.
struct ClosedIsland: View {
    let layout: NotchLayout
    let content: ClosedContent
    /// Set while a file is near: where its place starts, below the camera.
    var landingTop: CGFloat?
    let open: () -> Void

    /// One thing leaves before the next can be read. A value that only changes keeps its place and rolls.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.08)),
                                                       removal: .opacity.animation(.easeOut(duration: 0.08)))

    var body: some View {
        ZStack {
            if let landingTop {
                Landing().frame(maxHeight: .infinity).padding(.top, landingTop).padding(.bottom, landingTop > 0 ? 4 : 0).transition(Self.swap)
            } else if let event = content.hud {
                HUDView(event: event, height: layout.size.height).transition(Self.swap)
            } else if let item = content.items.first {
                shown(item).id(item.activity).transition(Self.swap)
            } else {
                Color.clear.modifier(ClosedButton(label: "jpy", open: open))
            }
        }
    }

    private func shown(_ item: CompactItem) -> some View {
        let offer = content.offer, isCall = offer != nil && item.activity == .calendar
        return ClosedItemView(item: item, layout: layout)
            .environment(\.component, item.activity)
            .modifier(ClosedButton(label: content.items.map { $0.spoken(isCall: isCall && $0 == item) }.joined(separator: ". "), open: open))
            .overlay(alignment: layout.isOneSided ? .leading : .trailing) {
                if let offer {
                    OfferButton(offer: offer)
                        .environment(\.component, item.activity)
                        .frame(width: layout.joinWidth, height: layout.size.height)
                        .offset(x: layout.isOneSided ? layout.wing - layout.joinWidth : 0)
                }
            }
    }
}

private struct Landing: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: ActivityID.shelf.symbol).font(.system(size: 12, weight: .bold))
            Text("Drop it here").font(.islandTitle)
        }
        .foregroundStyle(Theme.primary)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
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
        [activity.title, isCall ? "call" : nil, spokenText].compactMap { $0 }.joined(separator: ", ")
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
                            .fixedSize()
                            .padding(.leading, 8)
                    } else {
                        glyph
                    }
                }
                .side(.leading)
                value
                    .fixedSize()
                    .padding(.trailing, layout.hasJoin ? layout.joinWidth : 8)
                    .side(.trailing)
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

extension View {
    /// One side of the closed notch. It keeps to its edge, so it travels with the shape and is never cut off by it.
    func side(_ edge: Alignment) -> some View { frame(minWidth: 0, maxWidth: .infinity, alignment: edge) }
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
                .frame(width: offer.width, height: 20)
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
