import SwiftUI

/// The selected copy, large, with where and when it was made.
struct ClipboardPreview: View {
    let item: ClipboardItem
    let model: ClipboardModel

    /// More than fits on several screens, and still quick to lay out while arrowing through the list.
    private static let textLimit = 4000

    var body: some View {
        Tile(padding: 0) {
            VStack(spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(Theme.raised).frame(height: 1)
                details.padding(.horizontal, Theme.margin).padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview")
    }

    @ViewBuilder
    private var content: some View {
        switch item.kind {
        case .text: text(item.text)
        case .link: link
        case .color: if let color = ClipboardColor(item.text) { swatch(color) }
        case .image: picture
        case .file: files
        }
    }

    private func text(_ text: String) -> some View {
        FadingScroll {
            VStack(alignment: .leading, spacing: 10) {
                Text(text.prefix(Self.textLimit)).font(.islandBody).lineSpacing(3)
                if item.isTruncated || text.count > Self.textLimit {
                    Text("Only the start is shown. All of it is kept.").font(.islandCaption).foregroundStyle(Theme.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.margin)
        }
        // A new copy starts at the top.
        .id(item.id)
    }

    private var picture: some View {
        VStack(alignment: .leading, spacing: 10) {
            ClipboardPicture(item: item, model: model, size: .preview)
                .clipShape(.rect(cornerRadius: 6, style: .continuous))
                .accessibilityElement()
                .accessibilityLabel(item.found.flatMap { $0.isEmpty ? nil : "Image with the text \($0)" } ?? "Image")
            if let code = item.code, !code.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "qrcode").font(.islandBody).foregroundStyle(Theme.cyan).accessibilityLabel("QR code")
                    VStack(alignment: .leading, spacing: 1) {
                        // Where it leads, because the start of an address can pretend to be another site.
                        if let address = item.address { Text(ShelfLink(url: address).host).font(.islandBody).lineLimit(1).truncationMode(.head) }
                        Text(code).font(item.address == nil ? .islandBody : .islandCaption).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(item.address == nil ? Theme.primary : Theme.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(Theme.margin)
    }

    private var link: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: "link").font(.islandValue).foregroundStyle(Theme.cyan)
            Spacer(minLength: 0)
            Text(URL(string: item.text).map { ShelfLink(url: $0).host } ?? item.text).font(.islandValue).lineLimit(1).minimumScaleFactor(0.7)
            Text(item.text).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(Theme.margin)
    }

    private func swatch(_ color: ClipboardColor) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(color.color)
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
            HStack(alignment: .top, spacing: 12) {
                ForEach([("Hex", color.hex), ("RGB", color.rgb), ("HSL", color.hsl)], id: \.0) { fact($0.0, $0.1) }
            }
        }
        .padding(Theme.margin)
    }

    private var files: some View {
        FadingScroll {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(item.files.prefix(50), id: \.self) { path in
                    HStack(spacing: 10) {
                        Image(nsImage: model.pictures.fileIcon(path)).resizable().scaledToFit().frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text((path as NSString).lastPathComponent).font(.islandBody).lineLimit(1).truncationMode(.middle)
                            Text(((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath)
                                .font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.head)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.margin)
        }
        .id(item.id)
    }

    // MARK: Details

    private var details: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                fact("From", item.source.name)
                fact("Copied", copied)
            }
            GridRow {
                fact("Kind", item.kindName)
                measure
            }
        }
    }

    private var copied: String {
        let time = item.date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(item.date) { return "Today, \(time)" }
        if Calendar.current.isDateInYesterday(item.date) { return "Yesterday, \(time)" }
        return item.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
    }

    private var size: String { item.bytes.formatted(.byteCount(style: .file)) }

    private var measure: some View {
        switch item.kind {
        case .image: fact("Size", "\(item.width) x \(item.height), \(size)")
        case .text: fact("Size", "\(item.words.formatted()) \(item.words == 1 ? "word" : "words"), \(size)")
        case .file: fact("Folder", ((item.files.first ?? "") as NSString).deletingLastPathComponent.split(separator: "/").last.map(String.init) ?? "/")
        case .link, .color: fact("Size", size)
        }
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.islandCaption).foregroundStyle(Theme.secondary)
            Text(value).font(.islandBody).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
