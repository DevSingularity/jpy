import Foundation
import ImageIO
import Vision

/// What a picture says. A code can hold anything, so what could hide or fake something is taken out.
struct CaptureReading: Codable, Equatable, Sendable {
    enum Kind: String, Codable { case text, code }
    static let longest = 100_000
    let kind: Kind
    let text: String

    /// nil when nothing is left to see.
    init?(kind: Kind, _ raw: String) {
        let seen = raw.unicodeScalars.lazy.filter { $0 == "\n" || $0 == "\t" || $0 == "\u{200D}" || $0 == "\u{FE0F}"
            || !$0.properties.isDefaultIgnorableCodePoint && ![.control, .format].contains($0.properties.generalCategory) }
        let text = String(String.UnicodeScalarView(seen.prefix(Self.longest))).trimmingCharacters(in: .newlines)
        guard text.contains(where: { !$0.isWhitespace }) else { return nil }
        self.kind = kind
        // As the browser will read it, so letters that only look like others are seen here.
        self.text = kind == .code ? ShelfPasteboard.webURL(text)?.absoluteString ?? text : text
    }

    /// Lines with tabs, which stand where a picture has wide gaps.
    var looksLikeTable: Bool { kind == .text && text.split(separator: "\n").count { $0.contains("\t") } > 1 }

    /// The one web address a code holds. Everything else is only shown.
    var link: URL? { kind == .code ? ShelfPasteboard.webURL(text) : nil }
}

/// Reads on this Mac only.
enum CaptureReader {
    enum Mode: String { case text, code }
    enum Answer: Codable, Equatable, Sendable { case found(CaptureReading), nothing, failed }

    private static let option = "--read-capture"
    private static let limit = DispatchTimeInterval.seconds(20)
    /// Vision waits for other threads. On Swift's own few threads, several readings at once would wait for each other for ever.
    private static let queue = DispatchQueue(label: "jpy.capture.reader", qos: .userInitiated)

    /// In a second jpy, because macOS keeps 75 MB in a process that has read one picture. Tests have none and read in place.
    static func read(_ image: URL, as mode: Mode, joinsLines: Bool, helper: URL?) async -> Answer {
        guard let helper else { return await ClipboardImageReader.within(limit, on: queue) { readNow(image, as: mode, joinsLines: joinsLines) } ?? .failed }
        let answer = await ClipboardImageReader.ask(helper, [option, mode.rawValue, joinsLines ? "joined" : "lines", image.path], on: queue, .userInitiated)
        return answer.flatMap { try? JSONDecoder().decode(Answer.self, from: $0) } ?? .failed
    }

    /// The second jpy. Ends with its answer, or without one when Vision is stuck.
    static func answer(_ arguments: [String]) {
        guard arguments.count == 4, arguments[0] == option, let mode = Mode(rawValue: arguments[1]) else { return }
        Task.detached {
            let answer = await read(URL(filePath: arguments[3]), as: mode, joinsLines: arguments[2] == "joined", helper: nil)
            FileHandle.standardOutput.write((try? JSONEncoder().encode(answer)) ?? Data())
            exit(0)
        }
        dispatchMain()
    }

    /// Falls back to the other kind, because a picture with only a code has no text to grab.
    private static func readNow(_ image: URL, as mode: Mode, joinsLines: Bool) -> Answer {
        guard let source = CGImageSourceCreateWithURL(image as CFURL, nil),
              let picture = ClipboardImageReader.shrunk(image) ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else { return .failed }
        let text = mode == .text ? text(in: picture, joinsLines: joinsLines).flatMap { CaptureReading(kind: .text, $0) } : nil
        return (text ?? codes(in: picture).flatMap { CaptureReading(kind: .code, $0) }).map(Answer.found) ?? .nothing
    }

    private static func text(in picture: CGImage, joinsLines: Bool) -> String? {
        let read = fragments(in: picture, correctsLanguage: true), missed = TableReader.missed(in: picture, by: read)
        let first = TextLayout.arrange(read + missed, joinsLines: joinsLines)
        // Correction turns names in code into dictionary words.
        let result = first.isCode ? TextLayout.arrange(fragments(in: picture, correctsLanguage: false) + missed, joinsLines: joinsLines) : first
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

    static func pixels(_ box: CGRect, in picture: CGImage) -> CGRect {
        let width = CGFloat(picture.width), height = CGFloat(picture.height)
        return CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height)
    }
}
