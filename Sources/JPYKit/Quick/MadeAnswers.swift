import AppKit
import CoreImage.CIFilterBuiltins

/// "password 20".
enum Password {
    static func length(in text: String) -> Int? {
        text.wholeMatch(of: #/password\s+(\d{1,3})/#.ignoresCase()).flatMap { Int($0.1) }.flatMap { (8...128).contains($0) ? $0 : nil }
    }

    /// Without letters and digits that look alike, for the day somebody has to read it out.
    private static let kinds = ["abcdefghijkmnopqrstuvwxyz", "ABCDEFGHJKLMNPQRSTUVWXYZ", "23456789", "!#$%&*+-=?@_"].map(Array.init)

    /// With some of every kind, which many sites ask for. Trying again keeps every password that qualifies equally likely.
    static func make(_ length: Int) -> String {
        let all = kinds.flatMap { $0 }
        var random = SystemRandomNumberGenerator()
        while true {
            let letters = (0..<length).map { _ in all.randomElement(using: &random)! }
            if kinds.allSatisfy({ kind in letters.contains { kind.contains($0) } }) { return String(letters) }
        }
    }
}

/// "qr" and what the code says.
enum QRCode {
    /// More makes squares too small for a phone.
    static let longest = 1200

    static func text(in text: String) -> String? {
        guard text.prefix(3).lowercased() == "qr " else { return nil }
        let words = text.dropFirst(3).trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : words
    }

    /// A PNG with the white margin that readers need. nil when the text is too long.
    static func picture(of text: String) -> Data? {
        guard text.utf8.count <= longest else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        (filter.message, filter.correctionLevel) = (Data(text.utf8), "M")
        // The graphics processor would keep jpy awake after it.
        guard let image = filter.outputImage, let code = CIContext(options: [.useSoftwareRenderer: true]).createCGImage(image, from: image.extent) else { return nil }
        let margin = 3, side = code.width + 2 * margin, scale = max(1, 1024 / side)
        guard let context = CGContext(data: nil, width: side * scale, height: side * scale, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.interpolationQuality = .none
        context.draw(code, in: CGRect(x: margin * scale, y: margin * scale, width: code.width * scale, height: code.height * scale))
        return context.makeImage().flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
}
