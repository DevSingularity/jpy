import AppKit

/// Fixed sample contents. The pictures are drawn, so nothing is read from disk.
@MainActor
enum CaptureDemo {
    static let reading = CaptureReading(kind: .text, "Third quarter review\nRevenue grew 18% to 4.2 million\nChurn fell to 2.1%\nNext: ship the new editor by May")
    static let link = CaptureReading(kind: .code, "https://example.com/menu?table=12")
    static let long = CaptureReading(kind: .text, "Datenschutzgrundverordnungskonforme Verarbeitung personenbezogener Kundeninformationen\nGeschwindigkeitsbegrenzung auf der Donaudampfschifffahrtsgesellschaftsstraße\n" + String(repeating: "Rechtsschutzversicherungsgesellschaften prüfen Unterlagen. ", count: 400))
    static let table = CaptureReading(kind: .text, "Company\t2024\t2025\nMüller GmbH & Co\t1,204,000\t1,310,500\nDonaudampfschifffahrtsgesellschaft\t88,100\t85,300\nAcme\t7\t9")
    static let longLink = CaptureReading(kind: .code, "https://www.donaudampfschifffahrtsgesellschaft.example/speisekarten/sommerterrasse?tisch=12&sprache=deutsch&kampagne=" + String(repeating: "speisekarte-", count: 20))

    static let pictures = images.enumerated().map { index, entry in CapturePicture(url: entry.0, date: Date(timeIntervalSince1970: 1_788_279_600 - Double(index) * 600)) }

    static let images: [(URL, NSImage)] = [
        (0x274060, 0x8FC1E3, 0.72), (0xF3C9A5, 0x2F5D73, 0.4), (0xF4F5F7, 0x5B6BFF, 0.86), (0x1E1F24, 0x3DDC84, 0.55), (0xFFE9C7, 0xE4572E, 0.3), (0xDDE7E4, 0x44617B, 0.64),
    ].enumerated().map { index, look in (URL(fileURLWithPath: "/Sample/Capture 2026-03-11 at 10.1\(index).05.png"), window(look.0, look.1, look.2)) }

    /// A plain window with a sidebar, a heading and a block of colour.
    private static func window(_ back: UInt32, _ front: UInt32, _ share: CGFloat) -> NSImage {
        NSImage(size: CGSize(width: 320, height: 200), flipped: false) { frame in
            color(back).setFill()
            frame.fill()
            color(front).withAlphaComponent(0.25).setFill()
            CGRect(x: 0, y: 0, width: 72, height: 200).fill()
            color(front).setFill()
            NSBezierPath(roundedRect: CGRect(x: 92, y: 24, width: 208 * share, height: 96), xRadius: 8, yRadius: 8).fill()
            NSBezierPath(roundedRect: CGRect(x: 92, y: 152, width: 120, height: 14), xRadius: 4, yRadius: 4).fill()
            return true
        }
    }

    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
