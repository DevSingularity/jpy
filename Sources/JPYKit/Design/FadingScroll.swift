import SwiftUI

/// Vertical scrolling that fades out where there is more, so no row is cut by a hard edge.
struct FadingScroll<Content: View>: View {
    /// For a list that ends a tile: the fade lies in the margin below it, so it covers no row that fits.
    var bleeds = false
    @ViewBuilder let content: Content
    @State private var more = More()

    /// Where the list goes on.
    private struct More: Equatable { var isAbove = false, isBelow = false }

    private var bleed: CGFloat { bleeds ? Theme.margin : 0 }
    private let space = "fading-scroll"

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                // Not a preference: that is collected from every row of the list, each time.
                content.onGeometryChange(for: More.self) { [space, end = viewport.size.height - bleed] content in
                    let span = content.frame(in: .named(space))
                    return More(isAbove: span.minY < -1, isBelow: span.maxY > end + 1)
                } action: { more = $0 }
            }
            .contentMargins(.bottom, bleed, for: .scrollContent)
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(.named(space))
            .mask {
                VStack(spacing: 0) {
                    // Shorter, because a list opens on the row that matters, right at the top.
                    LinearGradient(colors: [more.isAbove ? .clear : .black, .black], startPoint: .top, endPoint: .bottom).frame(height: 4)
                    Color.black
                    LinearGradient(colors: [.black, more.isBelow ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: Theme.margin)
                }
            }
        }
        .padding(.bottom, -bleed)
    }
}
