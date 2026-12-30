import CoreGraphics
import Foundation
import ImageIO

/// Turns what the camera took into what the mirror showed.
enum MirrorPhoto {
    static func fileName(at date: Date) -> String {
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) at \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: .init(identifier: .gregorian))
        return "Photo \(date.formatted(style)).jpg"
    }

    static func crop(width: Int, height: Int, zoom: Double) -> CGRect {
        let size = CGSize(width: (Double(width) / zoom).rounded(), height: (Double(height) / zoom).rounded())
        return CGRect(x: ((Double(width) - size.width) / 2).rounded(), y: ((Double(height) - size.height) / 2).rounded(), width: size.width, height: size.height)
    }

    /// Slow. Call off the main thread.
    static func develop(_ data: Data, zoom: Double, isFlipped: Bool) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let whole = source.picture(upTo: 8192),
              let image = whole.cropping(to: crop(width: whole.width, height: whole.height, zoom: zoom)),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        if isFlipped {
            context.translateBy(x: CGFloat(image.width), y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage()?.encoded(as: .jpeg, quality: 0.92)
    }
}
