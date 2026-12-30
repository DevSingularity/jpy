import SwiftUI

extension View {
    /// The grey words in an empty AppKit field. AppKit draws its own again on every frame while the panel grows, and the main thread waits for the window server each time.
    func prompt(_ words: String, isShown: Bool) -> some View { modifier(Prompt(words: words, isShown: isShown)) }
}

private struct Prompt: ViewModifier {
    let words: String
    let isShown: Bool
    @Environment(\.letters) private var letters

    func body(content: Content) -> some View {
        content.background(alignment: .leading) {
            if isShown {
                // The field itself says the words to VoiceOver.
                Text(words).font(Font(letters.font(size: 17))).foregroundStyle(Theme.tertiary).lineLimit(1).accessibilityHidden(true)
            }
        }
    }
}
