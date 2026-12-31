import AppKit
import ImageIO
import UniformTypeIdentifiers

/// App icons, file icons and small versions of copied images.
@MainActor
final class ClipboardPictures {
    enum Size: Int { case row = 72, preview = 900 }

    private let rows = NSCache<NSString, NSImage>()
    private let previews = NSCache<NSString, NSImage>()
    private var appIcons: [String: NSImage?] = [:]
    /// Drawn sample pictures by item id.
    var samples: [String: NSImage] = [:]

    /// One large preview takes about 2 MB, a row thumbnail 20 KB.
    static let memoryLimit = 48 << 20

    init() {
        rows.totalCostLimit = Self.memoryLimit / 8
        previews.totalCostLimit = Self.memoryLimit
    }

    /// Up to 48 MB that only an open history needs. The small ones stay, so it opens complete.
    func forgetPreviews() { previews.removeAllObjects() }

    private func cache(_ size: Size) -> NSCache<NSString, NSImage> { size == .row ? rows : previews }

    func appIcon(_ bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let icon = appIcons[bundleID] { return icon }
        // Kept too when there is none. A copy from an app that is gone would ask again with every drawing.
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        appIcons.updateValue(icon, forKey: bundleID)
        return icon
    }

    /// Goes by type, so a slow or missing disk never holds up the list.
    func fileIcon(_ path: String) -> NSImage {
        let type: UTType = path.hasSuffix("/") ? .folder : UTType(filenameExtension: (path as NSString).pathExtension) ?? .data
        return NSWorkspace.shared.icon(for: type)
    }

    func cached(_ item: ClipboardItem, _ size: Size) -> NSImage? {
        samples[item.id] ?? cache(size).object(forKey: item.id as NSString)
    }

    func load(_ item: ClipboardItem, _ size: Size, from url: URL) async -> NSImage? {
        if let image = cached(item, size) { return image }
        let picture = await Task.detached(priority: .userInitiated) { Self.shrink(url, to: size.rawValue) }.value
        guard let picture else { return nil }
        let image = NSImage(cgImage: picture, size: .zero)
        cache(size).setObject(image, forKey: item.id as NSString, cost: picture.bytesPerRow * picture.height)
        return image
    }

    private nonisolated static func shrink(_ url: URL, to pixels: Int) -> CGImage? {
        CGImageSourceCreateWithURL(url as CFURL, nil)?.picture(upTo: pixels)
    }
}
