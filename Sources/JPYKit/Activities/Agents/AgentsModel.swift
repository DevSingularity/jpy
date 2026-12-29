import Foundation
import Observation

@MainActor @Observable
final class AgentsModel: ActivityModel {
    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
