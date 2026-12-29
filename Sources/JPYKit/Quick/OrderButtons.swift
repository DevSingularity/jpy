import SwiftUI

/// Moves one item of a list up or down, or takes it out.
struct OrderButtons<Item: Equatable>: View {
    let item: Item
    let title: String
    @Binding var list: [Item]
    var remove: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            Button("Move \(title) up", systemImage: "chevron.up") { list.shift(item, by: -1) }
                .disabled(list.first == item)
            Button("Move \(title) down", systemImage: "chevron.down") { list.shift(item, by: 1) }
                .disabled(list.last == item)
            if let remove {
                Button("Remove \(title)", systemImage: "minus.circle", action: remove).disabled(list.count == 1)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }
}

extension Array where Element: Equatable {
    mutating func shift(_ item: Element, by offset: Int) {
        guard let index = firstIndex(of: item), indices.contains(index + offset) else { return }
        swapAt(index, index + offset)
    }
}
