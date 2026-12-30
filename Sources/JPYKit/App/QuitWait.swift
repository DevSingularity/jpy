/// Quitting while something is still on its way. macOS gives a click on jpy to the copy that is leaving,
/// so opening it again meanwhile calls the quit off. Otherwise nothing would be open afterwards.
@MainActor
final class QuitWait {
    private var answer: ((Bool) -> Void)?

    func begin(until settled: @escaping () async -> Void, answer: @escaping (Bool) -> Void) {
        guard self.answer == nil else { return }
        self.answer = answer
        Task {
            await settled()
            end(quits: true)
        }
    }

    /// False when nothing was waiting.
    @discardableResult
    func callOff() -> Bool { end(quits: false) }

    @discardableResult
    private func end(quits: Bool) -> Bool {
        guard let answer else { return false }
        self.answer = nil
        answer(quits)
        return true
    }
}
