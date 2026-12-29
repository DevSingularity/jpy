import Foundation
import Vision

enum ClipboardTextRecognizer {
    /// Slow. Call off the main thread.
    static func text(in image: URL) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        try? VNImageRequestHandler(url: image).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return String(lines.joined(separator: "\n").prefix(ClipboardItem.excerptLength))
    }
}
