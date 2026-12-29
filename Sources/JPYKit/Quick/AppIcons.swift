import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keeps its size while the icon is on its way, so rows never move.
struct AppIconImage: View {
    let source: AppIcons.Source
    @State private var loaded: (source: AppIcons.Source, image: NSImage)?

    var body: some View {
        let image = AppIcons.cached(source) ?? (loaded?.source == source ? loaded?.image : nil)
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                GeometryReader { proxy in
                    let side = min(proxy.size.width, proxy.size.height)
                    RoundedRectangle(cornerRadius: side * 0.22, style: .continuous).fill(Theme.raised).padding(side * 0.08)
                }
            }
        }
        .task(id: source) {
            guard image == nil, let new = await AppIcons.load(source), !Task.isCancelled else { return }
            loaded = (source, new)
        }
    }
}

/// macOS builds an icon on first use, which can take longer than a frame.
@MainActor
enum AppIcons {
    enum Source: Hashable, Sendable {
        case app(String)
        case type(UTType)

        fileprivate var key: NSString {
            switch self {
            case .app(let path): path as NSString
            case .type(let type): "type:\(type.identifier)" as NSString
            }
        }
    }

    /// Twice the largest size shown.
    private nonisolated static let pixels = 192
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    /// By type, because a file's own icon can mean reading the file.
    static func source(for file: FileEntry) -> Source {
        .type(file.isFolder ? .folder : UTType(filenameExtension: (file.path as NSString).pathExtension) ?? .data)
    }

    static func cached(_ source: Source) -> NSImage? { cache.object(forKey: source.key) }

    static func load(_ source: Source) async -> NSImage? {
        guard let picture = await Task.detached(priority: .userInitiated, operation: { draw(source) }).value else { return nil }
        let image = NSImage(cgImage: picture, size: NSSize(width: pixels / 2, height: pixels / 2))
        cache.setObject(image, forKey: source.key)
        return image
    }

    /// Drawn here once, or the first frame that shows it would do the work after all.
    private nonisolated static func draw(_ source: Source) -> CGImage? {
        let icon = switch source {
        case .app(let path): NSWorkspace.shared.icon(forFile: path)
        case .type(let type): NSWorkspace.shared.icon(for: type)
        }
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
