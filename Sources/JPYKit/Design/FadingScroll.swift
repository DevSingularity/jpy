import SwiftUI

/// Vertical scrolling whose last points fade out while there is more below, so no row is cut by a hard edge.
struct FadingScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var hasMore = false

    private let fade: CGFloat = 24

    var body: some View {
        // Takes the space there is. A bare ScrollView asks for the height of all its rows.
        GeometryReader { _ in
            ScrollView(.vertical) {
                // Not a preference: that is collected from every row of the list, each time.
                content.onGeometryChange(for: Bool.self) { content in
                    content.bounds(of: .scrollView).map { content.size.height > $0.maxY + 1 } ?? false
                } action: { hasMore = $0 }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
                }
            }
        }
    }
}
