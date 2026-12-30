import SwiftUI

/// One line in a list of actions: what it does, what it is now, its keys.
struct ActionRow: View {
    let title: String
    var detail = ""
    var keys = ""
    let isSelected: Bool
    let run: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Text(title).font(.islandBody).lineLimit(1).layoutPriority(1)
                Spacer(minLength: 4)
                if !detail.isEmpty { Text(detail).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle) }
                if !keys.isEmpty { KeyCap(keys).fixedSize() }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(isSelected ? Theme.raisedHover : hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Between two groups.
    static var line: some View {
        Rectangle().fill(Theme.raised).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
    }
}
