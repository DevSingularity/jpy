import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

extension CGImageSource {
    /// No side is longer than `side` pixels. Turned the way the camera was held.
    func picture(upTo side: Int, at index: Int = 0) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(self, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ] as CFDictionary)
    }
}

extension CGImage {
    func encoded(as type: UTType, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, self, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

extension ImageRenderer {
    /// `cgImage` draws on the graphics processor, and that wakes the app every few seconds from then on.
    @MainActor func drawn(scale: CGFloat = 2) -> CGImage? {
        var picture: CGImage?
        // Rounded down, because a pixel that is only half covered shows as a seam along the edge.
        render(rasterizationScale: scale) { size, draw in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                          bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            context.scaleBy(x: scale, y: scale)
            draw(context)
            picture = context.makeImage()
        }
        return picture
    }
}
