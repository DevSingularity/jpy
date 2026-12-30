import SwiftUI

/// Walks from the newest copy to older ones, one step per press.
struct ClipboardSequence {
    struct Step: Equatable {
        var item: ClipboardItem
        var next: ClipboardItem?
    }

    static let pause: TimeInterval = 60

    /// Copies still to come, fixed at the first press. nil before it.
    private var remaining: [String]?
    private var lastPress = Date.distantPast

    mutating func reset() { remaining = nil }

    /// nil when there is no older copy left.
    mutating func step(through items: [ClipboardItem], now: Date) -> Step? {
        if now.timeIntervalSince(lastPress) > Self.pause { reset() }
        lastPress = now
        let known = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        // By date of copying, so copies that moved up after being used stay in their place here.
        let left = (remaining ?? items.sorted { $0.date > $1.date }.map(\.id)).filter { known[$0] != nil }
        remaining = Array(left.dropFirst())
        return left.first.flatMap { known[$0] }.map { Step(item: $0, next: left.dropFirst().first.flatMap { known[$0] }) }
    }
}

extension ClipboardSequence.Step {
    /// What was pasted left of the camera, what comes next right of it.
    var notice: HUDEvent {
        .clipboard(next.map { "Next: \(Self.short($0))" } ?? "Last one", leading: Self.short(item))
    }

    /// For when macOS does not let jpy press the keys: the copy is ready, and the next press brings the one after it.
    var copied: HUDEvent { .clipboard(next == nil ? "⌘V, last one" : "⌘V, then next", leading: Self.short(item)) }

    func spoken(pastes: Bool) -> String {
        guard pastes else { return "Copied \(item.title.prefix(80)). Command V pastes it.\(next == nil ? " That is the last one." : "")" }
        return "Pasted \(item.title.prefix(80)). \(next.map { "Next is \($0.title.prefix(80))." } ?? "That was the last one.")"
    }

    private static func short(_ item: ClipboardItem) -> String {
        let title = item.kind == .image && item.name == nil ? "Image" : item.title
        return title.count > 16 ? title.prefix(15).trimmingCharacters(in: .whitespaces) + "…" : title
    }
}

extension HUDEvent {
    /// `limit` is the kind for plain words, and shows even with the volume overlay turned off.
    static func clipboard(_ text: String, leading: String? = nil, symbol: String = "doc.on.clipboard.fill", tint: Color = Theme.cyan) -> HUDEvent {
        HUDEvent(kind: .paste, symbol: symbol, tint: tint, text: text, leading: leading)
    }

    static let onlyCopied = clipboard("⌘V pastes it", leading: "Copied")
}

extension ClipboardModel {
    /// Presses wait for each other, so fast ones never paste the wrong copy.
    func pasteNext(with paster: Paster, notify: @escaping (HUDEvent) -> Void) {
        guard !isDemo else { return }
        let paster = paster.pressingPaste
        lastTurn = Task { [before = lastTurn] in
            await before?.value
            await caughtUp()
            guard let step = sequence.step(through: items, now: .now) else { return notify(.clipboard("No older copies")) }
            let plain = options.isPlain(step.item.kind), payload = await payload(for: step.item)
            let write = { ClipboardWriter.write(step.item, payload, plain: plain, to: $0) }
            var pastes = canPaste
            if pastes { pastes = await paster.paste(write).value } else {
                put(write)
                dueOffer()
                paster.dismiss()
            }
            notify(pastes ? step.notice : step.copied)
            AccessibilityNotification.Announcement(step.spoken(pastes: pastes)).post()
            // The app reads the pasteboard in its own time.
            try? await Task.sleep(for: .milliseconds(170))
        }
    }
}
