import Foundation
import ImageIO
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
