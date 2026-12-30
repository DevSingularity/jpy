import SwiftUI

struct ShelfCard: View {
    let item: ShelfItem
    let model: ShelfModel

    static let pictureHeight: CGFloat = 84
    static let radius: CGFloat = 10

    private var isMissing: Bool { model.missing.contains(item.id) }
    private var isSelected: Bool { model.selection.contains(item.id) }

    var body: some View {
        VStack(spacing: 4) {
            picture
                .shelfPicture()
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: Self.radius, style: .continuous).strokeBorder(Theme.blue, lineWidth: 2)
                    }
                }
            Text(item.name).shelfName(isSelected ? Theme.primary : Theme.secondary)
        }
        .overlay { ShelfPointer(id: item.id, model: model) }
        .overlay(alignment: .top) {
            if isMissing { missingNotice.frame(height: Self.pictureHeight) }
        }
        .help(help)
        .task(id: item.content) { await model.loadThumbnail(for: item) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMissing ? "\(item.name), missing" : help)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(item.id) }
        .accessibilityAction(named: "Open") { if !isMissing { model.actions.open([item]) } }
        .accessibilityAction(named: "Remove from shelf") { model.remove([item.id]) }
    }

    @ViewBuilder
    private var picture: some View {
        switch item.content {
        case .file:
            if isMissing {
                Color.clear
            } else if let thumbnail = model.thumbnails[item.id] {
                // The overlay keeps a filling photo from widening the card.
                Color.clear.overlay {
                    Image(nsImage: thumbnail.image)
                        .resizable()
                        .aspectRatio(contentMode: thumbnail.fills ? .fill : .fit)
                        .padding(thumbnail.fills ? 0 : 8)
                }
            } else {
                Image(systemName: "doc.fill").font(.islandValue).foregroundStyle(Theme.tertiary)
            }
        case .link(let link):
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "link").font(.islandTitle).foregroundStyle(Theme.blue)
                excerpt(link.title ?? link.url.absoluteString, lines: 3)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .text(let text):
            excerpt(String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)), lines: 5)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func excerpt(_ text: String, lines: Int) -> some View {
        Text(text).font(.islandCaption).foregroundStyle(Theme.primary).lineLimit(lines)
    }

    private var missingNotice: some View {
        VStack(spacing: 8) {
            Text("Missing").font(.islandTitle).foregroundStyle(Theme.secondary)
            Button { model.remove([item.id]) } label: {
                Text("Remove")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.primary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
            }
            .buttonStyle(ChipStyle())
        }
    }

    private var help: String {
        switch item.content {
        case .file: item.name
        case .link(let link): link.title ?? link.url.absoluteString
        case .text(let text): String(text.prefix(200))
        }
    }
}

/// The parts every card has, also those of downloads.
extension View {
    func shelfPicture() -> some View {
        frame(maxWidth: .infinity)
            .frame(height: ShelfCard.pictureHeight)
            .background(Theme.raised)
            .clipShape(.rect(cornerRadius: ShelfCard.radius, style: .continuous))
    }

    func shelfName(_ color: Color = Theme.secondary) -> some View {
        font(.islandCaption).foregroundStyle(color).lineLimit(1).truncationMode(.middle).frame(height: 14)
    }
}
