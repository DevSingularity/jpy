import AppKit

/// Fixed sample contents. The pictures are drawn, so nothing is read from disk.
enum ShelfDemo {
    static func content() -> (items: [ShelfItem], thumbnails: [UUID: ShelfThumbnail], missing: Set<UUID>) {
        let photo = file("Harbour.heic"), invoice = file("Invoice 204.pdf"), gone = file("Old draft.pages")
        let link = ShelfItem(content: .link(ShelfLink(url: URL(string: "https://www.swift.org/documentation/")!, title: "The Swift language guide")))
        let text = ShelfItem(content: .text("Door code changes Friday. Ask Mina for the new one."))
        let chart = file("Signups.png")
        return ([photo, invoice, link, text, chart, gone, file("Brand kit.zip")],
                [photo.id: ShelfThumbnail(image: harbour, fills: true),
                 invoice.id: ShelfThumbnail(image: page, fills: false),
                 chart.id: ShelfThumbnail(image: bars, fills: true)],
                [gone.id])
    }

    static var downloads: [Download] {
        [Download(id: UUID(), name: "Harbour film.mov", percent: 42, amount: "42%", canCancel: true),
         Download(id: UUID(), name: "Steuererklärung 2026 Anlage Vorsorgeaufwand.pdf", percent: 100, amount: "100%", canCancel: true),
         Download(id: UUID(), name: "Live export.csv", amount: Int64(12_400_000).formatted(.byteCount(style: .file)))]
    }

    static var smaller: [ShelfSmallerQueue.Job] {
        [.init(source: URL(filePath: "/Sample/Geburtstagsfeier Großmutter 2026.mov"), purpose: .message, isRunning: true, percent: 37),
         .init(source: URL(filePath: "/Sample/Interview.wav"), purpose: .message)]
    }

    private static func file(_ name: String) -> ShelfItem {
        ShelfItem(content: .file(ShelfFile(bookmark: Data(), path: "/Sample/\(name)")))
    }

    private static func draw(_ width: CGFloat, _ height: CGFloat, _ body: @escaping () -> Void) -> NSImage {
        NSImage(size: CGSize(width: width, height: height), flipped: false) { _ in body(); return true }
    }

    private static func fill(_ hex: UInt32, _ path: NSBezierPath) {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1).setFill()
        path.fill()
    }

    private static func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> NSBezierPath {
        NSBezierPath(rect: CGRect(x: x, y: y, width: width, height: height))
    }

    private static let harbour = draw(160, 120) {
        fill(0xF3C9A5, rect(0, 0, 160, 120))
        fill(0xFFF1D6, NSBezierPath(ovalIn: CGRect(x: 88, y: 66, width: 26, height: 26)))
        let hills = NSBezierPath()
        hills.move(to: CGPoint(x: 0, y: 48))
        hills.curve(to: CGPoint(x: 160, y: 60), controlPoint1: CGPoint(x: 50, y: 100), controlPoint2: CGPoint(x: 96, y: 40))
        hills.line(to: CGPoint(x: 160, y: 0))
        hills.line(to: .zero)
        fill(0x6C7F93, hills)
        fill(0x2F5D73, rect(0, 0, 160, 46))
        let sail = NSBezierPath()
        sail.move(to: CGPoint(x: 66, y: 34))
        sail.line(to: CGPoint(x: 66, y: 76))
        sail.line(to: CGPoint(x: 90, y: 34))
        fill(0xFFFFFF, sail)
        fill(0x1C3644, rect(54, 27, 40, 6))
    }

    private static let page = draw(90, 116) {
        fill(0xFFFFFF, rect(0, 0, 90, 116))
        fill(0x222222, rect(10, 96, 34, 8))
        for row in 0..<5 { fill(0xC9CDD2, rect(10, 76 - CGFloat(row) * 11, row == 4 ? 40 : 70, 4)) }
        fill(0x222222, rect(52, 12, 28, 7))
    }

    private static let bars = draw(160, 140) {
        fill(0xF4F5F7, rect(0, 0, 160, 140))
        for (index, height) in [34, 48, 42, 66, 84].enumerated() {
            fill(index == 4 ? 0x2F6FED : 0xB4C7EE, rect(28 + CGFloat(index) * 22, 26, 15, CGFloat(height)))
        }
    }
}
