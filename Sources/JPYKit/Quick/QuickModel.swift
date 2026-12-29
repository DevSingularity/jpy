import Foundation
import Observation

/// Search across apps, commands, snippets and quick answers.
@MainActor @Observable
final class QuickModel {
    private let preferences: Preferences

    init(preferences: Preferences) { self.preferences = preferences }

    func start() {}
    func loadDemo() {}
}
