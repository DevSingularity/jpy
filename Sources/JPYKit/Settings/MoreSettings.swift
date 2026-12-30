import SwiftUI

/// What few people change, one click away. Search opens it by itself.
struct MoreSettings<Content: View>: View {
    @Environment(\.showsMoreSettings) private var isOpen
    @ViewBuilder let content: Content

    var body: some View {
        Section {
            Button { isOpen.wrappedValue.toggle() } label: {
                HStack {
                    Text("More")
                    Spacer()
                    Image(systemName: "chevron.right").font(.callout.weight(.semibold)).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen.wrappedValue ? 90 : 0))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("More")
            .accessibilityValue(isOpen.wrappedValue ? "Expanded" : "Collapsed")
        }
        if isOpen.wrappedValue { content }
    }
}

extension EnvironmentValues {
    /// Open outside the settings window, where nothing could open it.
    var showsMoreSettings: Binding<Bool> {
        get { self[ShowsMoreKey.self] }
        set { self[ShowsMoreKey.self] = newValue }
    }
}

private struct ShowsMoreKey: EnvironmentKey {
    static let defaultValue = Binding.constant(true)
}
