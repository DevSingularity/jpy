import SwiftUI

extension View {
    /// Pictures and groups that VoiceOver reads as one thing. Without the trait it leaves the value out.
    func spoken(_ label: String, value: String = "") -> some View {
        accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(value)
            .accessibilityAddTraits(.isStaticText)
    }

    /// Makes a thin text field as easy to click as a button, without moving anything around it.
    func easyToClick(by extra: CGFloat = 5, focus: @escaping () -> Void) -> some View {
        padding(.vertical, extra).contentShape(.rect).onTapGesture(perform: focus).padding(.vertical, -extra)
    }
}

/// Something to fix, for settings windows. The symbol has the colour, so the words stay readable in light and dark.
struct Caution: View {
    let text: String
    var isError = false

    init(_ text: String, isError: Bool = false) { (self.text, self.isError) = (text, isError) }

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: isError ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isError ? .red : .orange)
                .accessibilityHidden(true)
        }
        .font(.callout)
    }
}
