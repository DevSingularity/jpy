import Observation
import SwiftUI

struct HUDEvent: Equatable {
    enum Kind: Equatable { case volume, brightness, power, limit, paste }
    var kind: Kind
    var symbol: String
    var tint: Color
    /// 0...1, drawn as a bar.
    var level: Double?
    var text: String
    /// Words beside the symbol, for a notice that uses both sides of the camera.
    var leading: String?

    /// The answer to something the person does right now, unlike an alert that comes on its own.
    var isByHand: Bool { kind != .limit }
}

/// Shows one event at a time. What the person does shows at once, and an alert it covers returns for the rest of its time.
@MainActor @Observable
final class HUDCenter {
    private(set) var current: HUDEvent?
    @ObservationIgnored private var until = ContinuousClock.now
    @ObservationIgnored private var covered: (event: HUDEvent, left: Duration)?
    @ObservationIgnored private var dismissal: Task<Void, Never>?
    /// Less is too short to read.
    private static let shortest = Duration.seconds(1)

    func show(_ event: HUDEvent, for seconds: Double = 1.6) {
        let time = Duration.seconds(seconds)
        switch (current?.isByHand, event.isByHand) {
        case (true, false):
            covered = (event, time)
            return
        case (false, true):
            covered = current.map { ($0, max(until - .now, Self.shortest)) }
        case (_, true): break
        case (_, false): covered = nil
        }
        present(event, for: time)
    }

    private func present(_ event: HUDEvent, for time: Duration) {
        current = event
        until = .now + time
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: time)
            guard !Task.isCancelled, let self else { return }
            let next = covered
            covered = nil
            if let next { present(next.event, for: next.left) } else { current = nil }
        }
    }
}
