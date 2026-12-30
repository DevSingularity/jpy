import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Makes new pictures out of ones on the shelf. The original is only read, and nothing is ever written over.
enum ShelfPicture {
    enum Kind: CaseIterable {
        case jpeg, png, smaller

        var title: String {
            switch self {
            case .jpeg: "As JPEG"
            case .png: "As PNG"
            case .smaller: "Smaller, up to \(ShelfPicture.smallSide) pixels"
            }
        }
    }

    enum Failure: Error { case unreadable, animated, tooLarge }

    static let smallSide = 1600
    /// A small file can hold a picture that takes gigabytes once it is open.
    static let mostPixels = 200_000_000

    /// A GIF would lose its movement, and a drawing has no pixels to change.
    static func canChange(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .gif) && !type.conforms(to: .svg)
    }

    /// Slow. Call off the main thread. One picture, or one for each page. Leaves out where and when a photo was taken.
    static func make(_ kind: Kind, from url: URL, in folder: URL) throws -> [URL] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) })
        else { throw Failure.unreadable }
        let count = CGImageSourceGetCount(source), base = url.deletingPathExtension().lastPathComponent
        // A file can say it is something else than its name does.
        if count > 1, moving.contains(type.identifier) { throw Failure.animated }
        guard count > 1, paged.contains(type) else { return [try make(kind, from: source, at: CGImageSourceGetPrimaryImageIndex(source), named: base, in: folder)] }
        var made: [URL] = []
        do {
            for page in 0..<count { made.append(try make(kind, from: source, at: page, named: "\(base) page \(page + 1)", in: folder)) }
        } catch {
            // Half a document would pass for a whole one.
            made.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
        return made
    }

    private static let moving: Set = ["public.png", "org.webmproject.webp", "public.heics", "public.avis", "com.compuserve.gif"]
    private static let paged: Set<UTType> = [.tiff, .heic, .heif]

    private static func make(_ kind: Kind, from source: CGImageSource, at index: Int, named base: String, in folder: URL) throws -> URL {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw Failure.unreadable }
        guard kind == .smaller || width <= mostPixels / max(height, 1) else { throw Failure.tooLarge }
        let side = max(width, height)
        // Also turns the pixels the way the camera was held.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kind == .smaller ? min(side, smallSide) : side,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else { throw Failure.unreadable }
        let isPNG = kind == .png || (kind == .smaller && CGImageSourceGetType(source) as String? == UTType.png.identifier)
        let data = try isPNG ? encode(image, as: .png) : encode(opaque(image), as: .jpeg)
        return try ShelfMade.save(data, named: base + (kind == .smaller ? " small" : ""), type: isPNG ? "png" : "jpg", in: folder)
    }

    private static func encode(_ image: CGImage, as type: UTType) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw Failure.unreadable }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }
        return data as Data
    }

    /// JPEG has no see-through parts. White is what people expect behind them, not black.
    private static func opaque(_ image: CGImage) throws -> CGImage {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.unreadable }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(.white)
        context.fill(all)
        context.draw(image, in: all)
        guard let flat = context.makeImage() else { throw Failure.unreadable }
        return flat
    }
}
