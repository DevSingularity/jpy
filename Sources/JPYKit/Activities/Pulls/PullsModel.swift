import Foundation
import Observation

@MainActor @Observable
final class PullsModel: ActivityModel {
    private let connections: Connections
    private let preferences: Preferences

    init(connections: Connections, preferences: Preferences) {
        self.connections = connections
        self.preferences = preferences
    }

    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
