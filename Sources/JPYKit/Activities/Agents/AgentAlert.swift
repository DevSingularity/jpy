import Foundation

/// What Agents shows for a moment in the closed notch.
enum AgentAlert: Equatable {
    case limit(LimitAlert)
    case finished(String, failed: Bool)

    var event: HUDEvent {
        switch self {
        case .limit(let alert): alert.event
        case .finished(let name, let failed):
            HUDEvent(kind: .limit, symbol: failed ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                     tint: failed ? Theme.orange : Theme.violet, level: nil, text: "\(name) \(failed ? "stopped" : "done")")
        }
    }
}
