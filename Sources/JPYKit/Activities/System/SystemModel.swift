import Foundation
import Observation

@MainActor @Observable
final class SystemModel: ActivityModel {
    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
