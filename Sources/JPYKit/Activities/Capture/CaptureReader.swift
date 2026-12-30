import Foundation
import ImageIO
import Vision

/// What a picture says.
struct CaptureReading: Equatable, Sendable {
    enum Kind: Equatable { case text, code }
    var kind: Kind
    var text: String

    /// The one web address a code holds. Everything else is only shown.
    var link: URL? { kind == .code ? ShelfPasteboard.webURL(text) : nil }
}

/// Reads on this Mac only.
enum CaptureReader {
    enum Mode { case text, code }

    /// Vision waits for other threads. On Swift's own few threads, several readings at once would wait for each other for ever.
    private static let queue = DispatchQueue(label: "jpy.capture.reader", qos: .userInitiated)

    static func read(_ image: URL, as mode: Mode, joinsLines: Bool) async -> CaptureReading? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: readNow(image, as: mode, joinsLines: joinsLines)) }
        }
    }

    /// Falls back to the other kind, because a picture with only a code has no text to grab.
    private static func readNow(_ image: URL, as mode: Mode, joinsLines: Bool) -> CaptureReading? {
        guard let source = CGImageSourceCreateWithURL(image as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let text: () -> CaptureReading? = { Self.text(in: picture, joinsLines: joinsLines).map { CaptureReading(kind: .text, text: $0) } }
        let code: () -> CaptureReading? = { Self.codes(in: picture).map { CaptureReading(kind: .code, text: $0) } }
        return mode == .text ? text() ?? code() : code()
    }

    private static func text(in picture: CGImage, joinsLines: Bool) -> String? {
        let first = TextLayout.arrange(fragments(in: picture, correctsLanguage: true), joinsLines: joinsLines)
        // Correction turns names in code into dictionary words.
        let result = first.isCode ? TextLayout.arrange(fragments(in: picture, correctsLanguage: false), joinsLines: joinsLines) : first
        return result.text.isEmpty ? nil : result.text
    }

    private static func fragments(in picture: CGImage, correctsLanguage: Bool) -> [TextFragment] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = correctsLanguage
        try? VNImageRequestHandler(cgImage: picture).perform([request])
        return (request.results ?? []).compactMap { (result: VNRecognizedTextObservation) -> TextFragment? in
            result.topCandidates(1).first.map { TextFragment(text: $0.string, frame: pixels(result.boundingBox, in: picture)) }
        }
    }

    /// Several codes in one picture get a line each.
    private static func codes(in picture: CGImage) -> String? {
        let request = VNDetectBarcodesRequest()
        try? VNImageRequestHandler(cgImage: picture).perform([request])
        let results: [VNBarcodeObservation] = request.results ?? []
        let found: [String] = results.sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }.compactMap(\.payloadStringValue)
        let unique = found.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return unique.isEmpty ? nil : unique.joined(separator: "\n")
    }

    private static func pixels(_ box: CGRect, in picture: CGImage) -> CGRect {
        let width = CGFloat(picture.width), height = CGFloat(picture.height)
        return CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height)
    }
}
