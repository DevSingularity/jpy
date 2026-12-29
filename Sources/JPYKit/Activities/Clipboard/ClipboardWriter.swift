import AppKit
import UniformTypeIdentifiers

/// Puts a kept copy back on a pasteboard.
enum ClipboardWriter {
    static func write(_ item: ClipboardItem, _ payload: ClipboardPayload, plain: Bool = false, to pasteboard: NSPasteboard) {
        pasteboard.writeObjects(objects(for: item, payload, plain: plain))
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
            }
        case .link:
            content.setString(item.text, forType: .string)
            if !plain { content.setString(item.text, forType: .URL) }
        case .text, .color:
            content.setString(payload.text, forType: .string)
            if !plain, let rich = payload.rich { content.setData(rich.data, forType: .init(rich.type)) }
        }
        return [content]
    }
}
