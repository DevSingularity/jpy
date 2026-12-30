import Foundation
import ImageIO
import Vision

/// Finds the text and the QR code in a picture.
enum ClipboardImageReader {
    struct Reading: Equatable, Sendable {
        var text = ""
        /// Empty when there is no code.
        var code = ""
    }

    /// Reading time grows without bound above this. A small file can unpack to far more.
    static let maxPixels = 100_000_000.0

    /// Slow. Call off the main thread.
    static func read(_ image: URL) -> Reading {
        let text = VNRecognizeTextRequest(), codes = VNDetectBarcodesRequest()
        text.recognitionLevel = .accurate
        text.automaticallyDetectsLanguage = true
        codes.symbologies = [.qr]
        // One at a time, so a failure of the first does not lose the second.
        let smaller = shrunk(image)
        for request in [text, codes] {
            let handler = smaller.map { VNImageRequestHandler(cgImage: $0) } ?? VNImageRequestHandler(url: image)
            try? handler.perform([request])
        }
        let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let payloads = (codes.results ?? []).compactMap(\.payloadStringValue)
        return Reading(text: String(lines.joined(separator: "\n").prefix(ClipboardItem.excerptLength)),
                       code: payloads.first { ShelfPasteboard.webURL($0) != nil } ?? payloads.first ?? "")
    }

    /// nil when the picture can be read as it is.
    static func shrunk(_ image: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(image as CFURL, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = size[kCGImagePropertyPixelWidth] as? Double, let height = size[kCGImagePropertyPixelHeight] as? Double,
              width * height > maxPixels else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(width, height) * (maxPixels / (width * height)).squareRoot()),
        ] as CFDictionary)
    }
}
