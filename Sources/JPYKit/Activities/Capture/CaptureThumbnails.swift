import AppKit
import ImageIO

/// Small versions of the pictures, so scrolling the tile never decodes a whole screen.
@MainActor
final class CaptureThumbnails {
    private let cache = NSCache<NSURL, NSImage>()

    func cached(_ url: URL) -> NSImage? { cache.object(forKey: url as NSURL) }
    func keep(_ image: NSImage, for url: URL) { cache.setObject(image, forKey: url as NSURL) }

    func load(_ url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        let picture = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 400] as CFDictionary)
        }.value
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture, size: .zero)
        keep(image, for: url)
        return image
    }
}
