import SwiftUI

/// Vertical scrolling whose last points fade out while there is more below, so no row is cut by a hard edge.
struct FadingScroll<Content: View>: View {
    /// For a list that ends a tile: the fade lies in the margin below it, so it covers no row that fits.
    var bleeds = false
    @ViewBuilder let content: Content
    @State private var hasMore = false

    private var bleed: CGFloat { bleeds ? Theme.margin : 0 }
    private let space = "fading-scroll"

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content.background {
                    GeometryReader { Color.clear.preference(key: ScrollEnd.self, value: $0.frame(in: .named(space)).maxY) }
                }
            }
            .contentMargins(.bottom, bleed, for: .scrollContent)
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(.named(space))
            .onPreferenceChange(ScrollEnd.self) { end in
                let isMore = end > viewport.size.height - bleed + 1
                if isMore != hasMore { hasMore = isMore }
            }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Theme.margin)
                }
            }
        }
        .padding(.bottom, -bleed)
    }
}

private struct ScrollEnd: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
