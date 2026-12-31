/// The timers there are when somebody types something about one.
struct QuickTimers {
    var listed: [ListedTimer] = []
    var hasRoom = true

    /// What was typed, said so that nobody has to guess what happens to the others.
    func meant(_ action: QuickAction) -> [QuickAction] {
        switch action {
        case .timer(let seconds, let name, _): [hasRoom ? .timer(seconds, name: name, beside: listed.count) : .timersFull]
        case .stopTimer where listed.count > 1: listed.map(QuickAction.stopOne) + [.stopAll(listed.count)]
        default: [action]
        }
    }
}
