import Foundation

/// A copy in another language, the last of its other forms.
extension ClipboardModel {
    func translates(_ item: ClipboardItem) -> Bool {
        translator?.isOffered == true && (item.kind == .text || item.kind == .image) && ClipboardForm.source(item).contains(where: \.isLetter)
    }

    func hasForms(_ item: ClipboardItem) -> Bool { translates(item) || !ClipboardForm.all(for: item).isEmpty }

    /// Works only once somebody stays on that row, and only on the part that is shown.
    func translateShown() async {
        guard let translator, finder.pane == .forms, finder.chosen.count < 2, let item = finder.subject, translates(item), finder.actionIndex == forms.count - 1, translation?.id != item.id else { return }
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        let outcome = await translator.translate(String(ClipboardForm.source(item).prefix(2000)))
        if !Task.isCancelled { translation = (item.id, outcome) }
    }

    /// The whole copy. nil when there is nothing to paste, or somebody has moved on.
    func translated(_ text: String, of item: ClipboardItem) async -> String? {
        guard let outcome = await translator?.translate(text), finder.pane == .forms, finder.subject?.id == item.id else { return nil }
        translation = (item.id, outcome)
        if case .missing(let pair) = outcome { translator?.download(pair) }
        return if case .done(let translated, _) = outcome { translated } else { nil }
    }
}
