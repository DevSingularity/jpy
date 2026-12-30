import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// Makes a picture or video fit what GitHub takes, and leaves out where and with what it was made.
enum FeedbackMedia {
    enum Kind: String { case picture, video }

    enum Problem: LocalizedError, Equatable {
        case unsupported, tooLarge, tooLong(minutes: Int)

        var errorDescription: String? {
            switch self {
            case .unsupported: "Only pictures and videos can be added."
            case .tooLarge: "This is too large for GitHub, which takes 10 MB."
            case .tooLong(let minutes): "This video is too long for GitHub, which takes 10 MB. Trim it to about \(minutes) minutes."
            }
        }
    }

    /// For pictures, and for videos in a repository without a paid plan.
    static let limit = 10_000_000

    static func kind(of url: URL) -> Kind? { UTType(filenameExtension: url.pathExtension).flatMap(kind) }

    static func kind(_ type: UTType) -> Kind? { type.conforms(to: .image) ? .picture : type.conforms(to: .movie) ? .video : nil }

    // MARK: Pictures

    static func picture(_ data: Data, limit: Int = limit) throws -> (data: Data, type: String) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0, let type = CGImageSourceGetType(source) else { throw Problem.unsupported }
        // Drawing a moving picture again would stop it.
        if CGImageSourceGetCount(source) > 1, type as String == UTType.gif.identifier, let moving = withoutNotes(data) {
            guard moving.count <= limit else { throw Problem.tooLarge }
            return (moving, "gif")
        }
        // Photos are far smaller as JPEG, and text stays sharp as PNG.
        let isPhoto = [UTType.jpeg, .heic, .heif].contains { $0.identifier == type as String }
        for (edge, format) in [(8000, isPhoto ? UTType.jpeg : .png), (8000, .jpeg), (4000, .jpeg), (2000, .jpeg)] {
            guard let image = draw(source, longestEdge: edge) else { throw Problem.unsupported }
            if let new = encode(image, as: format), new.count <= limit { return (new, format == .png ? "png" : "jpg") }
        }
        throw Problem.tooLarge
    }

    static func preview(_ url: URL) async -> CGImage? {
        if kind(of: url) == .video {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 320)
            return try? await generator.image(at: .zero).image
        }
        return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { draw($0, longestEdge: 320) }
    }

    /// Upright and without the notes a camera adds, such as the place.
    private static func draw(_ source: CGImageSource, longestEdge: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                        kCGImageSourceThumbnailMaxPixelSize: longestEdge] as CFDictionary)
    }

    /// The frames of a GIF, their timing and how often they repeat. Comments and the notes of the app that made it stay out. nil when it is cut off.
    private static func withoutNotes(_ gif: Data) -> Data? {
        let bytes = [UInt8](gif)
        guard bytes.count > 13 else { return nil }
        func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 7) + 1) }
        /// Each block says how long it is, and an empty one ends the row.
        func end(ofBlocksAt start: Int) -> Int? {
            var at = start
            while at < bytes.count {
                let length = Int(bytes[at])
                at += length + 1
                if length == 0 { return at }
            }
            return nil
        }
        var at = 13 + table(bytes[10]), kept = gif.prefix(at)
        while at + 10 < bytes.count {
            let isFrame = bytes[at] == 0x2C
            guard isFrame || bytes[at] == 0x21, let next = end(ofBlocksAt: isFrame ? at + 11 + table(bytes[at + 9]) : at + 2) else { break }
            let isTiming = bytes[at + 1] == 0xF9, isRepeating = bytes[at + 1] == 0xFF && gif.dropFirst(at + 3).starts(with: "NETSCAPE2.0".utf8)
            if isFrame || isTiming || isRepeating { kept += bytes[at..<next] }
            at = next
        }
        guard at < bytes.count, bytes[at] == 0x3B else { return nil }
        return kept + [0x3B]
    }

    static func encode(_ image: CGImage, as type: UTType) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
