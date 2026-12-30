import SwiftUI

/// Several copies, numbered the way they will be pasted. Takes the place of the preview.
struct ClipboardChosen: View {
    let items: [ClipboardItem]
    let model: ClipboardModel

    var body: some View {
        Tile(padding: 0) {
            VStack(spacing: 0) {
                FadingScroll {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(items.indices, id: \.self) { place in row(items[place], place + 1) }
                    }
                    .padding(Theme.margin)
                }
                Rectangle().fill(Theme.raised).frame(height: 1)
                Text(note).font(.islandCaption).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(items.count == 1 ? "1 copy chosen" : "\(items.count) copies chosen")
    }

    private func row(_ item: ClipboardItem, _ number: Int) -> some View {
        HStack(spacing: 8) {
            Text(number.formatted()).font(.islandCaption).foregroundStyle(Theme.secondary).frame(minWidth: 16, alignment: .trailing)
            ClipboardIcon(item: item, model: model, side: 20)
            Text(item.title).font(.islandBody).lineLimit(1)
        }
        .opacity(isLeftOut(item) ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    private func isLeftOut(_ item: ClipboardItem) -> Bool { !items.areFiles && item.kind == .image && item.found?.isEmpty != false }

    private var note: String {
        if items.count == 1 { return "Go to another copy, also with a search, and press Command D to add it." }
        if items.areFiles { return "In the order you copied them, as files." }
        guard items.contains(where: { $0.kind == .image }) else { return "In the order you copied them, one per line, as plain text." }
        return "One per line, as plain text. Images give the words in them\(items.contains(where: isLeftOut) ? ", and those without any are left out." : ".")"
    }
}
