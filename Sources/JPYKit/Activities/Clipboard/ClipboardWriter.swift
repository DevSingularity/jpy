import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Puts a kept copy back on a pasteboard.
enum ClipboardWriter {
    static func write(_ item: ClipboardItem, _ payload: ClipboardPayload, plain: Bool = false, to pasteboard: NSPasteboard) {
        pasteboard.writeObjects(objects(for: item, payload, plain: plain))
    }

    /// Pictures and files stay files. As soon as text is among them all of it becomes text, one copy per line.
    static func objects(together entries: [ClipboardEntry], pictures: (ClipboardItem) -> URL?) -> [any NSPasteboardWriting] {
        if entries.map(\.item).areFiles {
            return entries.flatMap { entry in
                entry.item.kind == .image ? [pictures(entry.item)].compactMap { $0 as NSURL? } : entry.item.files.map { URL(fileURLWithPath: $0) as NSURL }
            }
        }
        let content = NSPasteboardItem()
        content.setString(entries.compactMap { entry in
            switch entry.item.kind {
            case .image: entry.item.found.flatMap { $0.isEmpty ? nil : $0 }
            case .file: entry.item.files.joined(separator: "\n")
            case .link: entry.item.text
            case .text, .color: entry.payload.text
            }
        }.joined(separator: "\n"), forType: .string)
        return [content]
    }

    static func objects(for item: ClipboardItem, _ payload: ClipboardPayload, plain: Bool = false) -> [any NSPasteboardWriting] {
        let content = NSPasteboardItem()
        switch item.kind {
        case .file:
            if !plain { return item.files.map { URL(fileURLWithPath: $0) as NSURL } }
            content.setString(item.files.joined(separator: "\n"), forType: .string)
        case .image:
            if plain, let found = item.found, !found.isEmpty {
                content.setString(found, forType: .string)
            } else if let data = payload.image {
                let type = item.image.flatMap { UTType(filenameExtension: ($0 as NSString).pathExtension) } ?? .png
                content.setData(data, forType: .init(type.identifier))
                let others = [UTType.png, .tiff].filter { $0 != type }.map { NSPasteboard.PasteboardType($0.identifier) }
                content.setDataProvider(ClipboardPictureConverter(data: data), forTypes: others)
            }
        case .link:
            content.setString(item.text, forType: .string)
            if !plain { content.setString(item.text, forType: .URL) }
        case .text, .color:
            content.setString(payload.text, forType: .string)
            if !plain { for rich in payload.rich { content.setData(rich.data, forType: .init(rich.type)) } }
        }
        return [content]
    }
}

/// Many apps take only PNG or only TIFF. The picture is converted when one of them asks, not before.
private final class ClipboardPictureConverter: NSObject, NSPasteboardItemDataProvider {
    private let data: Data
    init(data: Data) { self.data = data }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let wanted = UTType(type.rawValue),
              let converted = ClipboardReader.convert(source, to: wanted) else { return }
        item.setData(converted, forType: type)
    }
}

extension [ClipboardItem] {
    var areFiles: Bool { allSatisfy { $0.kind == .image || $0.kind == .file } }
}
