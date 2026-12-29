import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

struct ShelfThumbnail {
    var image: NSImage
    /// Photos fill their card. Documents and icons are shown whole.
    var fills: Bool

    static func make(for url: URL) async -> ShelfThumbnail? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 160, height: 160), scale: 2, representationTypes: .all)
        guard let result = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else { return nil }
        let isPhoto = UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
        return ShelfThumbnail(image: result.nsImage, fills: isPhoto && result.type != .icon)
    }
}
