import SwiftUI

/// Thumbnail, swatch, file icon or source app, whichever says most about the copy.
struct ClipboardIcon: View {
    let item: ClipboardItem
    let model: ClipboardModel
    var side: CGFloat = 26

    var body: some View {
        Group {
            switch item.kind {
            case .color:
                if let color = ClipboardColor(item.text)?.color { shape.fill(color).overlay { rim }.padding(inset) }
            case .image:
                ClipboardPicture(item: item, model: model, size: .row, fills: true).clipShape(shape).overlay { rim }.padding(inset)
            case .file:
                Image(nsImage: model.pictures.fileIcon(item.files.first ?? "")).resizable().scaledToFit()
            case .text, .link:
                if let icon = model.pictures.appIcon(item.source.bundleID) {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: item.kind == .link ? "link" : "text.alignleft")
                        .font(.islandTitle).foregroundStyle(Theme.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.raised, in: shape)
                        .padding(inset)
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    /// App icons carry empty space around them. This gives the rest the same optical size.
    private var inset: CGFloat { side * 0.08 }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 6, style: .continuous) }
    /// Keeps black swatches and dark screenshots visible on black.
    private var rim: some View { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
}

struct ClipboardPicture: View {
    let item: ClipboardItem
    let model: ClipboardModel
    let size: ClipboardPictures.Size
    var fills = false
    @State private var loaded: (id: String, image: NSImage)?
    @State private var isMissing = false

    var body: some View {
        // The small version stands in while the large one loads.
        let image = model.pictures.cached(item, size) ?? (loaded?.id == item.id ? loaded?.image : nil) ?? model.pictures.cached(item, .row)
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit)
                } else if isMissing {
                    Image(systemName: "photo").font(.islandTitle).foregroundStyle(Theme.tertiary)
                }
            }
            .task(id: item.id) {
                isMissing = false
                guard let url = model.imageURL(for: item) else { return }
                let image = await model.pictures.load(item, size, from: url)
                guard !Task.isCancelled else { return }
                loaded = image.map { (item.id, $0) }
                isMissing = image == nil
            }
    }
}
