import Observation
import SwiftUI

struct HUDEvent: Equatable {
    enum Kind: Equatable { case volume, brightness, power, limit }
    var kind: Kind
    var symbol: String
    var tint: Color
    /// 0...1, drawn as a bar.
    var level: Double?
    var text: String
    /// Words beside the symbol, for a notice that uses both sides of the camera.
    var leading: String?
}

@MainActor @Observable
final class HUDCenter {
    private(set) var current: HUDEvent?
    @ObservationIgnored private var dismissal: Task<Void, Never>?

    func show(_ event: HUDEvent, for seconds: Double = 1.6) {
        current = event
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.current = nil
        }
    }
}
