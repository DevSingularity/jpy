import Foundation
import Observation

@MainActor @Observable
final class TasksModel: ActivityModel {
    private let connections: Connections

    init(connections: Connections) {
        self.connections = connections
    }

    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
