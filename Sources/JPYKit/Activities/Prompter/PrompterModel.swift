import Foundation
import Observation

@MainActor @Observable
final class PrompterModel: ActivityModel {
    private let preferences: Preferences

    init(preferences: Preferences) {
        self.preferences = preferences
    }

    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
