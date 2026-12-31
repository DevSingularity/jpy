/// Quitting while something is still on its way. macOS gives a click on jpy to the copy that is leaving,
/// so opening it again meanwhile calls the quit off. Otherwise nothing would be open afterwards.
@MainActor
final class QuitWait {
    private var answer: ((Bool) -> Void)?
    private var wait: Task<Void, Never>?
    private var isFinal = false

    /// `isFinal` when the Mac shuts down, which nothing calls off.
    func begin(isFinal: Bool = false, until settled: @escaping () async -> Void, answer: @escaping (Bool) -> Void) {
        guard self.answer == nil else { return }
        self.answer = answer
        self.isFinal = isFinal
        wait = Task {
            await settled()
            // Called off meanwhile, this must not end a later wait.
            if !Task.isCancelled { end(quits: true) }
        }
    }

    /// False when nothing was waiting.
    @discardableResult
    func callOff() -> Bool { isFinal ? false : end(quits: false) }

    @discardableResult
    private func end(quits: Bool) -> Bool {
        guard let answer else { return false }
        self.answer = nil
        wait?.cancel()
        answer(quits)
        return true
    }
}
