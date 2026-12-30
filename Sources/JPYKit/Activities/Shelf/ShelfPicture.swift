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

    struct Failure: Error {}

    static let smallSide = 1600
    /// A small file can hold a picture that takes gigabytes once it is open.
    static let mostPixels = 200_000_000

    /// A GIF would lose its movement, and a drawing has no pixels to change.
    static func canChange(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image) && !type.conforms(to: .gif) && !type.conforms(to: .svg)
    }

    /// Slow. Call off the main thread. Leaves out where and when a photo was taken.
    static func make(_ kind: Kind, from url: URL, in folder: URL) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw Failure() }
        guard kind == .smaller || width <= mostPixels / max(height, 1) else { throw Failure() }
        let side = max(width, height)
        // Also turns the pixels the way the camera was held.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: kind == .smaller ? min(side, smallSide) : side,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Failure() }
        let isPNG = kind == .png || (kind == .smaller && UTType(filenameExtension: url.pathExtension) == .png)
        let base = url.deletingPathExtension().lastPathComponent
        let data = try isPNG ? encode(image, as: .png) : encode(opaque(image), as: .jpeg)
        return try ShelfMade.save(data, named: base + (kind == .smaller ? " small" : ""), type: isPNG ? "png" : "jpg", in: folder)
    }

    private static func encode(_ image: CGImage, as type: UTType) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw Failure() }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure() }
        return data as Data
    }

    /// JPEG has no see-through parts. White is what people expect behind them, not black.
    private static func opaque(_ image: CGImage) throws -> CGImage {
        guard ![.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure() }
        let all = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(.white)
        context.fill(all)
        context.draw(image, in: all)
        guard let flat = context.makeImage() else { throw Failure() }
        return flat
    }
}
