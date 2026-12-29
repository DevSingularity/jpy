import Foundation
import Vision

/// Finds the text and the QR code in a picture.
enum ClipboardImageReader {
    struct Reading: Equatable, Sendable {
        var text = ""
        /// Empty when there is no code.
        var code = ""
    }

    /// Slow. Call off the main thread.
    static func read(_ image: URL) -> Reading {
        let text = VNRecognizeTextRequest(), codes = VNDetectBarcodesRequest()
        text.recognitionLevel = .accurate
        text.automaticallyDetectsLanguage = true
        codes.symbologies = [.qr]
        // One at a time, so a failure of the first does not lose the second.
        for request in [text, codes] { try? VNImageRequestHandler(url: image).perform([request]) }
        let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let payloads = (codes.results ?? []).compactMap(\.payloadStringValue)
        return Reading(text: String(lines.joined(separator: "\n").prefix(ClipboardItem.excerptLength)),
                       code: payloads.first { ShelfPasteboard.webURL($0) != nil } ?? payloads.first ?? "")
    }
}
