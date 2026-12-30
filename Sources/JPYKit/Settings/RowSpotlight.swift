import AppKit
import SwiftUI

/// Scrolls to the row a search led to and marks it for a moment.
struct RowSpotlight: NSViewRepresentable {
    let navigation: SettingsNavigation

    func makeNSView(context: Context) -> SpotlightView { SpotlightView() }

    func updateNSView(_ view: SpotlightView, context: Context) {
        guard let hit = navigation.row, let row = hit.row else { return }
        view.show(row, for: hit) { if navigation.row == hit { navigation.row = nil } }
    }
}

@MainActor
final class SpotlightView: NSView {
    private let mark = CALayer()
    private var search: Task<Void, Never>?
    private var wanted: SettingsHit?
    private(set) var shown: CGRect?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        mark.cornerRadius = 8
        mark.cornerCurve = .continuous
        mark.borderWidth = 2
        mark.opacity = 0
        layer?.addSublayer(mark)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { true }

    /// A page that is still being built when the describing starts stays silent, so it settles first and gets another round.
    func show(_ row: String, for hit: SettingsHit, done: @escaping () -> Void) {
        guard hit != wanted else { return }
        wanted = hit
        search?.cancel()
        search = Task { [weak self] in
            for _ in 0..<4 {
                try? await Task.sleep(for: .milliseconds(150))
                let isFound = await SettingsRows.describing {
                    for _ in 0..<8 {
                        guard !Task.isCancelled, let self else { return true }
                        if self.point(at: row) { return true }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    return false
                }
                if isFound { break }
            }
            if !Task.isCancelled { self?.wanted = nil; done() }
        }
    }

    private func point(at row: String) -> Bool {
        guard let scroll = scrollView, let frame = frame(of: row, in: scroll) else { return false }
        point(at: frame, in: scroll)
        return true
    }

    /// In the coordinates of the document. Results in the sidebar carry the same words, so only this side counts.
    private func frame(of row: String, in scroll: NSScrollView) -> CGRect? {
        guard let window, let content = window.contentView, let document = scroll.documentView else { return nil }
        let columns = convert(bounds, to: nil)
        return SettingsRows.texts(in: content).lazy.filter { $0.text == row }.map { window.convertFromScreen($0.frame) }
            .first { $0.width > 0 && $0.minX >= columns.minX && $0.maxX <= columns.maxX }.map { document.convert($0, from: nil) }
    }

    private var scrollView: NSScrollView? {
        guard let content = window?.contentView else { return nil }
        let here = convert(bounds, to: nil)
        func find(_ view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView, here.contains(CGPoint(x: scroll.convert(scroll.bounds, to: nil).midX, y: here.midY)) { return scroll }
            return view.subviews.lazy.compactMap(find).first
        }
        return find(content)
    }

    private func point(at frame: CGRect, in scroll: NSScrollView) {
        guard let document = scroll.documentView else { return }
        // A third from the top reads better than the middle.
        let clip = scroll.contentView
        let highest = max(0, document.frame.height - clip.bounds.height)
        let target = document.isFlipped ? frame.minY - clip.bounds.height / 3 : frame.maxY - clip.bounds.height * 2 / 3
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: min(max(target, 0), highest)))
        scroll.reflectScrolledClipView(clip)

        shown = frame
        let row = convert(document.convert(frame, to: nil), from: nil)
        let inset: CGFloat = 26
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mark.frame = CGRect(x: bounds.minX + inset - 8, y: row.minY - 9, width: bounds.width - (inset - 8) * 2, height: row.height + 18)
        mark.borderColor = NSColor.controlAccentColor.cgColor
        mark.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
        CATransaction.commit()
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        (fade.values, fade.keyTimes, fade.duration) = ([0, 1, 1, 0], [0, 0.08, 0.75, 1], 2)
        mark.add(fade, forKey: "fade")
    }
}

/// Finds rows by their text, the way VoiceOver does. The pages belong to their components, so they carry no identifiers.
@MainActor
enum SettingsRows {
    /// SwiftUI describes its views only while an assistive app is there, and starts a moment after it is asked to.
    static func describing<Result>(_ body: () async -> Result) async -> Result {
        let attribute = "AXEnhancedUserInterface" as NSString
        let set = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        let wasOn = NSApplication.shared.perform(NSSelectorFromString("accessibilityAttributeValue:"), with: attribute)?.takeUnretainedValue() as? Bool ?? false
        if !wasOn { NSApplication.shared.perform(set, with: true as NSNumber, with: attribute) }
        defer { if !wasOn { NSApplication.shared.perform(set, with: false as NSNumber, with: attribute) } }
        return await body()
    }

    static func texts(in element: Any) -> [(text: String, frame: CGRect)] {
        guard let element = element as? NSObject else { return [] }
        func get(_ name: String) -> Any? { element.responds(to: NSSelectorFromString(name)) ? element.perform(NSSelectorFromString(name))?.takeUnretainedValue() : nil }
        let frame = (element as? any NSAccessibilityElementProtocol)?.accessibilityFrame() ?? .zero
        let own = ["accessibilityValue", "accessibilityLabel", "accessibilityTitle"].compactMap { get($0) as? String }.filter { !$0.isEmpty }.map { ($0, frame) }
        return own + ((get("accessibilityChildren") as? [Any]) ?? []).flatMap(texts)
    }
}
