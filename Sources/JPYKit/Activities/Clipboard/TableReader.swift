import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Finds a table in a picture, on this Mac only and only when somebody asks.
enum TableReader {
    enum Answer: Codable, Equatable, Sendable { case found(PictureTable), nothing, failed }

    /// Not tried on anything older.
    static var isOffered: Bool { if #available(macOS 26, *) { true } else { false } }

    private static let option = "--read-table"
    private static let limit = DispatchTimeInterval.seconds(40)
    private static let queue = DispatchQueue(label: "jpy.table.reader", qos: .userInitiated)

    /// In a second jpy, because macOS keeps its models in a process that has read a picture. Tests have none and read in place.
    static func read(_ image: URL, helper: URL?) async -> Answer {
        guard let helper else {
            return await ClipboardImageReader.within(limit, on: queue) {
                guard let picture = picture(image) else { return .failed }
                return table(in: picture).map(Answer.found) ?? .nothing
            } ?? .failed
        }
        return await ClipboardImageReader.ask(helper, [option, image.path], on: queue, .userInitiated).flatMap { try? JSONDecoder().decode(Answer.self, from: $0) } ?? .failed
    }

    /// The second jpy. Ends with its answer, or without one when Vision is stuck.
    static func answer(_ arguments: [String]) {
        guard arguments.count == 2, arguments[0] == option else { return }
        Task.detached {
            let answer = await read(URL(filePath: arguments[1]), helper: nil)
            FileHandle.standardOutput.write((try? JSONEncoder().encode(answer)) ?? Data())
            exit(0)
        }
        dispatchMain()
    }

    private static func picture(_ image: URL) -> CGImage? {
        ClipboardImageReader.shrunk(image) ?? CGImageSourceCreateWithURL(image as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    /// What Vision left out, which can be whole columns of a wide picture. Each place gets a look of its own.
    static func missed(in picture: CGImage, by known: [TextFragment]) -> [TextFragment] {
        observations(in: picture, .fast).flatMap { parts(Self.words($0, in: picture)) }
            .filter { piece in !known.contains { $0.frame.intersects(piece.frame) } }
            .prefix(500).compactMap { piece in
                let height = piece.frame.height, text = closer(piece.frame.insetBy(dx: -height, dy: -height / 2), in: picture)
                // What is only a number is one. Anything else may be an icon that looked like a letter.
                let isNumber = piece.text.count > 1 && piece.text.allSatisfy { $0.isNumber || ".,".contains($0) }
                return text.isEmpty && !isNumber ? nil : TextFragment(text: text.isEmpty ? piece.text : text, frame: piece.frame)
            }
    }

    private static func closer(_ place: CGRect, in picture: CGImage) -> String {
        picture.cropping(to: place.integral).map { observations(in: $0, .accurate).map(\.string).joined(separator: " ") } ?? ""
    }

    /// Apple's own request for tables leaves out columns of wide ones. Vision's quick way finds every place and reads badly, the accurate one is the other way round.
    static func table(in picture: CGImage) -> PictureTable? {
        let words = observations(in: picture, .accurate).flatMap { Self.words($0, in: picture) }
        let quick = observations(in: picture, .fast).flatMap { parts(Self.words($0, in: picture)) }
        let missed = words.filter { word in !quick.contains { $0.frame.contains(CGPoint(x: word.frame.midX, y: word.frame.midY)) } }
        guard let grid = TableGrid(places: quick + missed, words: words) else { return nil }
        return PictureTable(grid.filled { closer($0, in: picture) })
    }

    private struct Line { var string: String, text: VNRecognizedText, box: CGRect }

    private static func observations(in picture: CGImage, _ level: VNRequestTextRecognitionLevel) -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.automaticallyDetectsLanguage = level == .accurate
        // Numbers and names are not in a dictionary.
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: picture).perform([request])
        return (request.results ?? []).compactMap { (result: VNRecognizedTextObservation) -> Line? in
            result.topCandidates(1).first.map { Line(string: $0.string, text: $0, box: result.boundingBox) }
        }
    }

    /// Two columns that stand close come as one line. The space between them is wider than between words.
    private static func parts(_ words: [TextFragment]) -> [TextFragment] {
        words.reduce(into: []) { (parts: inout [TextFragment], word: TextFragment) in
            if let last = parts.last, word.frame.minX - last.frame.maxX < min(last.frame.height, word.frame.height) * 0.7 {
                parts[parts.count - 1] = TextFragment(text: last.text + " " + word.text, frame: last.frame.union(word.frame))
            } else {
                parts.append(word)
            }
        }
    }

    private static func words(_ line: Line, in picture: CGImage) -> [TextFragment] {
        line.string.split(separator: " ").map { word in
            let box = (try? line.text.boundingBox(for: word.startIndex..<word.endIndex))?.boundingBox ?? line.box
            return TextFragment(text: String(word), frame: CaptureReader.pixels(box, in: picture))
        }
    }
}
