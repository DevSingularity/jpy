import AppKit

/// Fixed sample history. The pictures are drawn, so nothing is read from the pasteboard or the store.
enum ClipboardDemo {
    /// When the samples take place, whatever the clock says.
    static func noon(_ now: Date) -> Date { Calendar.current.startOfDay(for: now).addingTimeInterval(12 * 3600) }

    static func content(now: Date) -> (items: [ClipboardItem], pictures: [String: NSImage]) {
        let noon = noon(now)
        let safari = ClipboardSource(bundleID: "com.apple.Safari", name: "Safari")
        let notes = ClipboardSource(bundleID: "com.apple.Notes", name: "Notes")
        let terminal = ClipboardSource(bundleID: "com.apple.Terminal", name: "Terminal")
        let preview = ClipboardSource(bundleID: "com.apple.Preview", name: "Preview")
        let finder = ClipboardSource(bundleID: "com.apple.finder", name: "Finder")
        let mail = ClipboardSource(bundleID: "com.apple.mail", name: "Mail")

        func item(_ id: String, _ kind: ClipboardItem.Kind, _ text: String, _ source: ClipboardSource, minutes: Double,
                  files: [String] = []) -> ClipboardItem {
            var item = ClipboardItem(id: id, kind: kind, text: text, files: files, source: source, date: noon.addingTimeInterval(-minutes * 60))
            item.bytes = text.utf8.count
            item.words = ClipboardReader.wordCount(text)
            return item
        }

        var address = item("address", .text, "Studio Nord\nHarbour Street 14, 3rd floor\n0150 Oslo", notes, minutes: 9000)
        address.isPinned = true
        var chart = item("chart", .image, "", preview, minutes: 14)
        (chart.width, chart.height, chart.bytes, chart.found) = (1440, 900, 248_000, "Signups this week")

        return ([
            item("reply", .text, """
                Thanks for the quick turnaround. The second version reads much better, and the opening now says what we do.

                Two small things before we print:
                1. The address on the back is the old one.
                2. Use the darker blue on the cover.

                Can you send the final file by Thursday?
                """, mail, minutes: 2),
            item("link", .link, "https://www.swift.org/documentation/", safari, minutes: 6),
            chart,
            item("blue", .color, "#2F6FED", safari, minutes: 31),
            item("command", .text, "git log --oneline --since=yesterday", terminal, minutes: 48),
            item("files", .file, "", finder, minutes: 95, files: ["/Sample/Cover final.pdf", "/Sample/Back.pdf", "/Sample/Fonts/"]),
            item("quote", .text, "Make the important thing easy to see, and everything else easy to ignore.", notes, minutes: 1500),
            item("room", .link, "https://meet.example.com/studio-weekly", mail, minutes: 1620),
            item("orange", .color, "hsl(18, 100%, 59%)", safari, minutes: 1700),
            address,
        ], ["chart": chartPicture])
    }

    static let shorter = "Thanks, the second version reads much better. Before we print, please update the address on the back and use the darker blue on the cover. Can you send the final file by Thursday?"

    static let pictureOfATable: ClipboardEntry = {
        var item = ClipboardItem(id: "table", kind: .image, text: "", found: "Company\n2024\n2025\nAcme\n7\n9", source: ClipboardSource(bundleID: "com.apple.Safari", name: "Safari"), date: .now)
        (item.width, item.height, item.bytes, item.code) = (1200, 640, 182_000, "")
        return ClipboardEntry(item: item, payload: ClipboardPayload())
    }()

    static let tables: [(name: String, rows: [[String]])] = [
        ("short", [["Company", "2024", "2025"], ["Müller GmbH & Co", "1,204,000", "1,310,500"], ["Sørensen", "", "88,100"], ["Acme", "7", "9"]]),
        ("long", [["Gesellschaft", "Geschwindigkeit", "Zuständigkeit", "Uhrzeit", "Betrag"]] + (1...30).map { ["Donaudampfschifffahrtsgesellschaft \($0)", "Höchstgeschwindigkeit", "Rechtsabteilung", "12:30 PM", $0 == 1 ? "=SUM(E2:E9)" : "\($0),250.00"] }),
        ("loading", []), ("none", []),
    ]

    private static let chartPicture = NSImage(size: CGSize(width: 640, height: 400), flipped: false) { rect in
        NSColor(white: 0.97, alpha: 1).setFill()
        rect.fill()
        "Signups this week".draw(at: CGPoint(x: 48, y: 322), withAttributes: [
            .font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: NSColor(white: 0.13, alpha: 1),
        ])
        for (index, height) in [70, 104, 92, 148, 132, 188, 236].enumerated() {
            NSColor(srgbRed: 0.18, green: 0.44, blue: 0.93, alpha: index == 6 ? 1 : 0.35).setFill()
            NSBezierPath(roundedRect: CGRect(x: 48 + index * 80, y: 48, width: 56, height: height), xRadius: 8, yRadius: 8).fill()
        }
        return true
    }
}
