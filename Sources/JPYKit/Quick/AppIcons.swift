import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keeps its size while the icon is on its way, so rows never move.
struct AppIconImage: View {
    let source: AppIcons.Source
    var size = AppIcons.Size.row
    @State private var loaded: (source: AppIcons.Source, image: NSImage)?

    var body: some View {
        // The small one stands in while the large one loads.
        let image = AppIcons.cached(source, size) ?? (loaded?.source == source ? loaded?.image : nil) ?? AppIcons.cached(source, .row)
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
            guard AppIcons.cached(source, size) == nil, let new = await AppIcons.load(source, size), !Task.isCancelled else { return }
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

    /// In pixels, twice the size it is shown at. A row takes 9 KB, a preview 150 KB.
    enum Size: Int, CaseIterable, Sendable { case row = 48, preview = 192 }

    private static let caches = Dictionary(uniqueKeysWithValues: Size.allCases.map { size in
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = size == .row ? 120 : 8
        return (size, cache)
    })

    /// By type, because a file's own icon can mean reading the file.
    static func source(for file: FileEntry) -> Source {
        .type(file.isFolder ? .folder : UTType(filenameExtension: (file.path as NSString).pathExtension) ?? .data)
    }

    static func cached(_ source: Source, _ size: Size) -> NSImage? { caches[size]?.object(forKey: source.key) }

    static func load(_ source: Source, _ size: Size) async -> NSImage? {
        guard let picture = await Task.detached(priority: .userInitiated, operation: { draw(source, pixels: size.rawValue) }).value else { return nil }
        let image = NSImage(cgImage: picture, size: NSSize(width: size.rawValue / 2, height: size.rawValue / 2))
        caches[size]?.setObject(image, forKey: source.key)
        return image
    }

    /// Drawn here once, or the first frame that shows it would do the work after all.
    private nonisolated static func draw(_ source: Source, pixels: Int) -> CGImage? {
        let icon = switch source {
        case .app(let path): NSWorkspace.shared.icon(forFile: path)
        case .type(let type): NSWorkspace.shared.icon(for: type)
        }
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
