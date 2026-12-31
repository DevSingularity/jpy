import AppKit
import SwiftUI

/// Plain text that shows "- [ ]" as a box to tick. The characters stay in the text.
final class NoteTextView: NSTextView {
    var placeholder = "" { didSet { if placeholder != oldValue { needsDisplay = true } } }
    var onSizeStep: (Int) -> Void = { _ in }
    var onFocusChange: (Bool) -> Void = { _ in }
    private var items: [NoteChecklist.Item] = []
    private var sums: [NoteSum] = []

    /// Built by hand to get a layout manager, which can restyle text without changing it.
    static func make() -> NoteTextView {
        let storage = NSTextStorage(), layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        return NoteTextView(frame: .zero, textContainer: container)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocusChange(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange(false) }
        return resigned
    }

    // MARK: Checklists

    func styleChecklists() {
        items = NoteChecklist.items(in: string)
        sums = NoteSum.all(in: string)
        space()
        let all = NSRange(location: 0, length: (string as NSString).length)
        layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: all)
        layoutManager?.removeTemporaryAttribute(.strikethroughStyle, forCharacterRange: all)
        for item in items {
            layoutManager?.addTemporaryAttribute(.foregroundColor, value: NSColor.clear, forCharacterRange: item.mark)
            guard item.isDone else { continue }
            layoutManager?.addTemporaryAttributes([
                .foregroundColor: Strength.tertiary.nsColor, .strikethroughStyle: NSUnderlineStyle.single.rawValue,
            ], forCharacterRange: item.words)
        }
        needsDisplay = true
    }

    /// Leaves room between boxes, and lines the words up whether an item is done or not.
    private func space() {
        // An input method is still composing here.
        guard let textStorage, let font, !hasMarkedText() else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = (font.pointSize * 0.3).rounded()
        var widths: [String: CGFloat] = [:]
        func width(_ range: NSRange) -> CGFloat {
            let text = (string as NSString).substring(with: range)
            if let known = widths[text] { return known }
            let width = (text as NSString).size(withAttributes: [.font: font]).width
            widths[text] = width
            return width
        }
        /// Only where it differs, or every key would lay out the whole note again.
        func set(_ key: NSAttributedString.Key, _ value: NSObject?, from start: Int, to end: Int) {
            let range = NSRange(location: start, length: end - start)
            guard range.length > 0 else { return }
            var same = NSRange()
            let old = textStorage.attribute(key, at: start, longestEffectiveRange: &same, in: range) as? NSObject
            guard old != value || same != range else { return }
            if let value { textStorage.addAttribute(key, value: value, range: range) } else { textStorage.removeAttribute(key, range: range) }
        }
        let widest = ("x" as NSString).size(withAttributes: [.font: font]).width
        var spaced = 0, kerned = 0
        textStorage.beginEditing()
        for item in items {
            let state = NSRange(location: item.mark.location + 3, length: 1), extra = widest - width(state)
            set(.kern, nil, from: kerned, to: state.location)
            set(.kern, extra as NSNumber, from: state.location, to: state.location + 1)
            kerned = state.location + 1
            // Long items wrap under their own words, not under the box.
            let hanging = paragraph.mutableCopy() as! NSMutableParagraphStyle
            let line = (string as NSString).paragraphRange(for: item.mark)
            hanging.headIndent = width(NSRange(location: line.location, length: item.words.location - line.location)) + extra
            set(.paragraphStyle, paragraph, from: spaced, to: line.location)
            set(.paragraphStyle, hanging, from: line.location, to: NSMaxRange(line))
            spaced = NSMaxRange(line)
        }
        set(.kern, nil, from: kerned, to: textStorage.length)
        set(.paragraphStyle, paragraph, from: spaced, to: textStorage.length)
        textStorage.endEditing()
        typingAttributes[.kern] = nil
        typingAttributes[.paragraphStyle] = paragraph
    }

    private func box(for item: NoteChecklist.Item) -> NSRect? {
        guard let layoutManager, let textContainer, let font else { return nil }
        let glyphs = layoutManager.glyphRange(forCharacterRange: item.mark, actualCharacterRange: nil)
        let bounds = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let middle = line.minY + layoutManager.location(forGlyphAt: glyphs.location).y - font.capHeight / 2
        let side = font.pointSize.rounded()
        return NSRect(x: bounds.minX + textContainerOrigin.x + 0.5, y: (middle + textContainerOrigin.y - side / 2).rounded() + 0.5, width: side, height: side)
    }

    private func toggle(_ item: NoteChecklist.Item) {
        let mark = NSRange(location: item.mark.location + 3, length: 1), selection = selectedRange()
        let new = item.isDone ? " " : "x"
        guard shouldChangeText(in: mark, replacementString: new) else { return }
        textStorage?.replaceCharacters(in: mark, with: new)
        didChangeText()
        setSelectedRange(selection)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let point = convert(event.locationInWindow, from: nil)
        if let item = items.first(where: { box(for: $0)?.insetBy(dx: -4, dy: -4).contains(point) == true }) { return toggle(item) }
        super.mouseDown(with: event)
    }

    /// Ticks for the selected lines, or the one with the cursor.
    func toggleChecklist() {
        let lines = selectedLines, old = (string as NSString).substring(with: lines), new = NoteChecklist.toggled(old)
        guard new != old, shouldChangeText(in: lines, replacementString: new) else { return }
        let isOneLine = !old.contains("\n"), cursor = selectedRange().location + (new as NSString).length - lines.length
        textStorage?.replaceCharacters(in: lines, with: new)
        didChangeText()
        // On one line the cursor stays at its word. Several lines stay selected, to change them back.
        setSelectedRange(isOneLine ? NSRange(location: max(lines.location, cursor), length: 0) : NSRange(location: lines.location, length: (new as NSString).length))
        window?.makeFirstResponder(self)
    }

    /// Whole lines, without the line break after the last one.
    private var selectedLines: NSRange {
        let text = string as NSString
        var start = 0, end = 0
        text.getLineStart(&start, end: nil, contentsEnd: &end, for: selectedRange())
        // A selection that ends at the start of a line does not mean that line.
        let selection = selectedRange()
        if selection.length > 0, end == NSMaxRange(selection), end > start, text.character(at: end - 1) == 10 { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    // MARK: Sums

    /// Writes the faint answer into the note. false when the cursor is not at the end of a sum.
    @discardableResult
    private func keepAnswer() -> Bool {
        guard selectedRange().length == 0, let sum = sums.first(where: { $0.end == selectedRange().location }) else { return false }
        insertText(sum.insertion, replacementRange: selectedRange())
        return true
    }

    override func insertTab(_ sender: Any?) {
        if !keepAnswer() { super.insertTab(sender) }
    }

    private func draw(_ sum: NoteSum) {
        guard let layoutManager, let textContainer, let font, sum.end > 0 else { return }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: sum.end - 1, length: 1), actualCharacterRange: nil)
        let last = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
        // An answer on a ticked line is as done as its words.
        let isDone = items.contains { $0.isDone && NSMaxRange($0.words) == sum.end }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: isDone ? Strength.tertiary.nsColor : insertionPointColor ?? .white]
        if isDone { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        // The cursor stands between the two and fills a plain space.
        let gap: CGFloat = isDone ? 0 : 3
        NSAttributedString(string: sum.insertion, attributes: attributes)
            .draw(at: NSPoint(x: last.maxX + textContainerOrigin.x + gap, y: last.minY + textContainerOrigin.y))
    }

    override func insertNewline(_ sender: Any?) {
        keepAnswer()
        guard selectedRange().length == 0 else { return super.insertNewline(sender) }
        switch NoteChecklist.continuation(at: selectedRange().location, in: string) {
        case .insert(let start): insertText(start, replacementRange: selectedRange())
        case .end(let mark): insertText("", replacementRange: mark)
        case nil: super.insertNewline(sender)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        for item in items {
            guard let box = box(for: item), box.intersects(dirtyRect) else { continue }
            let path = NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4)
            guard item.isDone else {
                Strength.secondary.nsColor.setStroke()
                path.lineWidth = 1.5
                path.stroke()
                continue
            }
            insertionPointColor.setFill()
            path.fill()
            let tick = NSBezierPath(), side = box.width
            tick.move(to: NSPoint(x: box.minX + side * 0.26, y: box.minY + side * 0.53))
            tick.line(to: NSPoint(x: box.minX + side * 0.43, y: box.minY + side * 0.7))
            tick.line(to: NSPoint(x: box.minX + side * 0.75, y: box.minY + side * 0.32))
            tick.lineWidth = 1.8
            tick.lineCapStyle = .round
            tick.lineJoinStyle = .round
            NSColor.black.setStroke()
            tick.stroke()
        }
        sums.forEach(draw)
        guard string.isEmpty, !placeholder.isEmpty else { return }
        NSAttributedString(string: placeholder, attributes: [
            .font: font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: Strength.tertiary.nsColor,
        ]).draw(at: NSPoint(x: textContainerInset.width, y: textContainerInset.height))
    }

    // MARK: Keys and pasting

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers {
            case "+", "=": onSizeStep(1); return true
            case "-": onSizeStep(-1); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Plain text only, even when pasting rich text from a browser or Notes.
    override func paste(_ sender: Any?) {
        if !pasteList(from: Clipboard.general) { pasteAsPlainText(sender) }
    }

    func pasteList(from pasteboard: NSPasteboard) -> Bool {
        guard let text = pasteboard.string(forType: .string),
              let list = NoteChecklist.pasted(text, at: selectedRange().location, in: string) else { return false }
        insertText(list, replacementRange: selectedRange())
        return true
    }
}
