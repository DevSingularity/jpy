import AppKit
import ImageIO
import UniformTypeIdentifiers

/// App icons, file icons and small versions of copied images.
@MainActor
final class ClipboardPictures {
    enum Size: Int { case row = 72, preview = 900 }

    private let cache = NSCache<NSString, NSImage>()
    private var appIcons: [String: NSImage] = [:]
    /// Drawn sample pictures by item id.
    var samples: [String: NSImage] = [:]

    /// One large preview takes about 2 MB, a row thumbnail 20 KB.
    static let memoryLimit = 48 << 20

    init() { cache.totalCostLimit = Self.memoryLimit }

    func appIcon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let icon = appIcons[bundleID] { return icon }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        appIcons[bundleID] = icon
        return icon
    }

    /// Goes by type, so a slow or missing disk never holds up the list.
    func fileIcon(_ path: String) -> NSImage {
        let type: UTType = path.hasSuffix("/") ? .folder : UTType(filenameExtension: (path as NSString).pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: type)
    }

    func cached(_ item: ClipboardItem, _ size: Size) -> NSImage? {
        samples[item.id] ?? cache.object(forKey: Self.key(item, size))
    }

    func load(_ item: ClipboardItem, _ size: Size, from url: URL) async -> NSImage? {
        if let image = cached(item, size) { return image }
        let picture = await Task.detached(priority: .userInitiated) { Self.shrink(url, to: size.rawValue) }.value
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture, size: .zero)
        cache.setObject(image, forKey: Self.key(item, size), cost: picture.bytesPerRow * picture.height)
        return image
    }

    private static func key(_ item: ClipboardItem, _ size: Size) -> NSString { "\(size.rawValue) \(item.id)" as NSString }

    private nonisolated static func shrink(_ url: URL, to pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }
}
