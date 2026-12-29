import SwiftUI

/// Vertical scrolling whose last points fade out while there is more below, so no row is cut by a hard edge.
struct FadingScroll<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var hasMore = false

    private let fade: CGFloat = 24
    private let space = "fading-scroll"

    var body: some View {
        GeometryReader { viewport in
            ScrollView(.vertical) {
                content.background {
                    GeometryReader { Color.clear.preference(key: ScrollEnd.self, value: $0.frame(in: .named(space)).maxY) }
                }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .coordinateSpace(.named(space))
            .onPreferenceChange(ScrollEnd.self) { end in
                let isMore = end > viewport.size.height + 1
                if isMore != hasMore { hasMore = isMore }
            }
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, hasMore ? .clear : .black], startPoint: .top, endPoint: .bottom).frame(height: fade)
                }
            }
        }
    }
}

private struct ScrollEnd: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
