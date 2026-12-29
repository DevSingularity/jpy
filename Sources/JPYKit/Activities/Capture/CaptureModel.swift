import Observation

@MainActor @Observable
final class CaptureModel: ActivityModel {
    let preferences: Preferences

    init(preferences: Preferences? = nil) { self.preferences = preferences ?? Preferences(defaults: nil) }

    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}
}
