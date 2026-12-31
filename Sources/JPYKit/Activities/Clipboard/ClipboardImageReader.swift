import Foundation
import ImageIO
import os
import Vision

/// Finds the text and the QR code in a picture.
enum ClipboardImageReader {
    /// nil is what could not be read in time, and empty is nothing found.
    struct Reading: Codable, Equatable, Sendable {
        var text: String?
        var code: String?
    }

    /// Reading time grows without bound above this. A small file can unpack to far more.
    static let maxPixels = 100_000_000.0

    /// Vision can stall for minutes and does not always stop when told to. A thread of its own keeps that away from everything else,
    /// and one for all pictures keeps stalled ones from piling up.
    private static let queue = DispatchQueue(label: "jpy.clipboard.pictures", qos: .utility)

    /// This program, once it is the app. Tests have none and read in place.
    @MainActor static var helper: URL?
    private static let option = "--read-picture"

    /// macOS keeps 75 MB of models in a process that has read one picture, until it ends. So a second jpy reads it and is gone.
    static func readApart(_ image: URL, within limit: DispatchTimeInterval, helper: URL?) async -> Reading {
        guard let helper else { return await read(image, within: limit) }
        return await ask(helper, [option, image.path], on: queue, .utility).flatMap { try? JSONDecoder().decode(Reading.self, from: $0) } ?? Reading()
    }

    /// What the second jpy prints. nil when it could not start.
    static func ask(_ helper: URL, _ arguments: [String], on queue: DispatchQueue, _ quality: QualityOfService) async -> Data? {
        await withCheckedContinuation { done in
            queue.async {
                let process = Process(), pipe = Pipe()
                process.executableURL = helper
                process.arguments = arguments
                process.qualityOfService = quality
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return done.resume(returning: nil) }
                let answer = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                done.resume(returning: answer)
            }
        }
    }

    /// The second jpy. Ends with its answer, and that also ends a picture Vision is stuck on.
    static func answer(_ arguments: [String]) {
        guard arguments.count == 2, arguments[0] == option else { return }
        Task.detached {
            let reading = await read(URL(filePath: arguments[1]), within: .seconds(120))
            FileHandle.standardOutput.write((try? JSONEncoder().encode(reading)) ?? Data())
            exit(0)
        }
        dispatchMain()
    }

    static func read(_ image: URL, within limit: DispatchTimeInterval) async -> Reading {
        // The code first: it is quick, and it is what the picture is for.
        let codes = VNDetectBarcodesRequest(), text = VNRecognizeTextRequest()
        codes.symbologies = [.qr]
        text.recognitionLevel = .accurate
        text.automaticallyDetectsLanguage = true
        let payloads = await perform(codes, on: image, within: limit) { (found: [VNBarcodeObservation]) in found.compactMap(\.payloadStringValue) }
        let lines = await perform(text, on: image, within: limit) { (found: [VNRecognizedTextObservation]) in found.compactMap { $0.topCandidates(1).first?.string } }
        return Reading(text: lines.map { String($0.joined(separator: "\n").prefix(ClipboardItem.excerptLength)) },
                       code: payloads.map { $0.first { ShelfPasteboard.webURL($0) != nil } ?? $0.first ?? "" })
    }

    private static func perform<Found>(_ request: VNImageBasedRequest, on image: URL, within limit: DispatchTimeInterval, read: @escaping @Sendable ([Found]) -> [String]) async -> [String]? {
        nonisolated(unsafe) let request = request
        return await within(limit, on: queue, stop: { request.cancel() }) {
            let handler = shrunk(image).map { VNImageRequestHandler(cgImage: $0) } ?? VNImageRequestHandler(url: image)
            try? handler.perform([request])
            return read((request.results ?? []).compactMap { $0 as? Found })
        }
    }

    /// nil when the time ran out. Work that never got its turn by then is left out.
    static func within<Result: Sendable>(_ limit: DispatchTimeInterval, on queue: DispatchQueue, stop: @escaping @Sendable () -> Void = {},
                                         _ work: @escaping @Sendable () -> Result) async -> Result? {
        await withCheckedContinuation { continuation in
            let waiting = OSAllocatedUnfairLock<CheckedContinuation<Result?, Never>?>(initialState: continuation)
            @Sendable func answer(_ result: Result?) -> Bool {
                let first = waiting.withLock { waiting in defer { waiting = nil }; return waiting }
                first?.resume(returning: result)
                return first != nil
            }
            queue.async { if waiting.withLock({ $0 != nil }) { _ = answer(work()) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + limit) { if answer(nil) { stop() } }
        }
    }

    /// nil when the picture can be read as it is.
    static func shrunk(_ image: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(image as CFURL, nil),
              let size = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = size[kCGImagePropertyPixelWidth] as? Double, let height = size[kCGImagePropertyPixelHeight] as? Double,
              width * height > maxPixels else { return nil }
        return source.picture(upTo: Int(max(width, height) * (maxPixels / (width * height)).squareRoot()))
    }
}
