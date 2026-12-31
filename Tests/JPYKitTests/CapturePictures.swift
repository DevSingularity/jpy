import AppKit
import CoreImage
@testable import JPYKit

/// Draws the pictures the tests read, so none of them needs the screen.
enum CapturePictures {
    struct Line {
        var text: String
        var x: CGFloat
        var y: CGFloat
    }

    static func text(_ lines: [Line], size: CGSize, font: NSFont = .systemFont(ofSize: 28)) throws -> URL {
        try save(size) {
            for line in lines { (line.text as NSString).draw(at: CGPoint(x: line.x, y: size.height - line.y - font.pointSize), withAttributes: [.font: font, .foregroundColor: NSColor.black]) }
        }
    }

    /// Cells in columns of the same width, without lines around them. In a wide picture Vision's accurate way leaves out most of these.
    static func table(_ rows: [[String]], column: CGFloat = 220) throws -> URL {
        let lines = rows.enumerated().flatMap { row, cells in cells.enumerated().map { Line(text: $1, x: 30 + CGFloat($0) * column, y: 30 + CGFloat(row) * 48) } }
        return try text(lines, size: CGSize(width: 60 + CGFloat(rows[0].count) * column, height: 60 + CGFloat(rows.count) * 48))
    }

    static func code(_ payload: String) throws -> URL {
        let filter = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": Data(payload.utf8)])
        guard let output = filter?.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(output, from: output.extent) else { throw CocoaError(.featureUnsupported) }
        let side = CGFloat(image.width) + 80
        return try save(CGSize(width: side, height: side)) {
            NSGraphicsContext.current?.cgContext.draw(image, in: CGRect(x: 40, y: 40, width: image.width, height: image.height))
        }
    }

    static func blank() throws -> URL { try save(CGSize(width: 200, height: 120)) {} }

    private static func save(_ size: CGSize, _ draw: () -> Void) throws -> URL {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.featureUnsupported) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        NSColor.white.setFill()
        CGRect(origin: .zero, size: size).fill()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let file = FileManager.default.temporaryDirectory.appending(path: "capture-test-\(UUID().uuidString).png")
        try bitmap.representation(using: .png, properties: [:])?.write(to: file)
        return file
    }
}
