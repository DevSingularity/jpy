import SwiftUI

/// Vertical scrolling that fades out where there is more, so no row is cut by a hard edge.
struct FadingScroll<Content: View>: View {
    /// For a list that ends a tile: the fade lies in the margin below it, so it covers no row that fits.
    var bleeds = false
    @ViewBuilder let content: Content
    @State private var hasMore = false
    @State private var isScrolled = false

    private var bleed: CGFloat { bleeds ? Theme.margin : 0 }
    private let space = "fading-scroll"

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content.background {
                    GeometryReader { Color.clear.preference(key: ScrollSpan.self, value: [$0.frame(in: .named(space))]) }
                }
            }
            .contentMargins(.bottom, bleed, for: .scrollContent)
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(.named(space))
            .onPreferenceChange(ScrollSpan.self) { spans in
                guard let span = spans.first else { return }
                let isMore = span.maxY > viewport.size.height - bleed + 1, isPast = span.minY < -1
                if isMore != hasMore { hasMore = isMore }
                if isPast != isScrolled { isScrolled = isPast }
            }
            .mask {
                VStack(spacing: 0) {
                    // Shorter, because a list opens on the row that matters, right at the top.
                    LinearGradient(colors: [isScrolled ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: 4)
                    Color.black
                    LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Theme.margin)
                }
            }
        }
        .padding(.bottom, -bleed)
    }
}

private struct ScrollSpan: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}
