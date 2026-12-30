/// Keeps back what can wait during a focus round, and says it once the round is over.
@MainActor
final class HeldAlerts {
    /// More would be a lecture. The newest ones stay.
    static let limit = 3

    private(set) var waiting: [(event: HUDEvent, seconds: Double)] = []
    /// A focus round is on.
    var isHolding = false { didSet { if isHolding != oldValue { sayNext() } } }
    /// The open panel hides what the closed notch would say.
    var isCovered = false { didSet { if isCovered != oldValue { sayNext() } } }
    private let show: (HUDEvent, Double) -> Void
    /// Between two of them, so they do not run into each other.
    private let pause: Duration
    private var saying: Task<Void, Never>?

    init(pause: Duration = .milliseconds(400), show: @escaping (HUDEvent, Double) -> Void) {
        (self.pause, self.show) = (pause, show)
    }

    func say(_ event: HUDEvent, for seconds: Double) {
        guard isHolding || saying != nil || !waiting.isEmpty else { return show(event, seconds) }
        waiting.removeAll { $0.event == event }
        waiting = (waiting + [(event, seconds)]).suffix(Self.limit)
    }

    private func sayNext() {
        guard saying == nil, !isHolding, !isCovered, !waiting.isEmpty else { return }
        saying = Task { [weak self] in
            while let self, !isHolding, !isCovered, !waiting.isEmpty {
                let (event, seconds) = waiting.removeFirst()
                show(event, seconds)
                try? await Task.sleep(for: .seconds(seconds) + pause)
            }
            self?.saying = nil
            // Something can have changed during the last pause.
            self?.sayNext()
        }
    }
}

extension Services {
    /// During a round, and until the offer of a break beside the camera is gone.
    var holdsAlerts: Bool {
        guard timer.options.holdsAlerts, timer.countdown.session?.isFocus == true else { return false }
        return timer.countdown.isRunning || timer.announcesEnd
    }
}
