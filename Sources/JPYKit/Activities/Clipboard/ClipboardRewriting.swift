import Foundation

/// A copy in other words. The copy itself is never changed.
extension ClipboardModel {
    /// Asked when the history opens, because somebody can turn the model on or off at any time.
    func refreshWriter() async {
        guard let writer else { return writerState = nil }
        writerState = await Task.detached { writer.state() }.value
    }

    /// Some words are needed before there is anything to say in another way.
    func rewrites(_ item: ClipboardItem) -> Bool {
        writerState == .ready && (item.kind == .text || item.kind == .image) && ClipboardForm.source(item).split(maxSplits: 2, whereSeparator: \.isWhitespace).count > 2
    }

    func rewrite(of item: ClipboardItem, as rewording: Rewording) -> CopyWriter.Outcome? { reworded?.id == item.id ? reworded?.texts[rewording] : nil }

    /// The model is writing what is on screen.
    var isRewriting: Bool {
        guard case .reworded(let rewording) = shownLater, let item = finder.subject else { return false }
        return rewrite(of: item, as: rewording) == nil
    }

    enum RewriteStep { case paste, tryAgain, nothing }

    /// What Return does on the chosen row.
    var rewriteStep: RewriteStep {
        guard case .reworded(let rewording) = shownLater, let item = finder.subject else { return .paste }
        return switch rewrite(of: item, as: rewording) {
        case .done: .paste
        case let outcome?: outcome.isFinal ? .nothing : .tryAgain
        case nil: .nothing
        }
    }

    /// Only once somebody stays on that row. Leaving it, or Escape, cancels the task and with it the model.
    func rewriteShown() async {
        guard let writer, case .reworded(let rewording) = shownLater, let item = finder.subject, rewrite(of: item, as: rewording) == nil else { return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        // The start of a longer copy is too long already.
        let outcome = await writer.rewrite(ClipboardForm.source(item), as: rewording)
        guard !Task.isCancelled else { return }
        var texts = reworded?.id == item.id ? reworded?.texts ?? [:] : [:]
        texts[rewording] = outcome
        reworded = (item.id, texts)
    }

    /// What Return pastes: only words that were on screen. After a failure it tries again.
    func rewritten(_ rewording: Rewording, of item: ClipboardItem) -> String? {
        guard let outcome = rewrite(of: item, as: rewording) else { return nil }
        if case .done(let text) = outcome { return text }
        if !outcome.isFinal {
            reworded?.texts[rewording] = nil
            rewriteAttempts += 1
        }
        return nil
    }
}
