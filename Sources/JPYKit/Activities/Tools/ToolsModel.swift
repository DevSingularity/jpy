import Foundation
import Observation

@MainActor @Observable
final class ToolsModel: ActivityModel {
    let preferences: Preferences
    let awake: KeepAwake
    let colors: ColorPicker
    let microphone: Microphone

    init(awake: KeepAwake? = nil, colors: ColorPicker? = nil, microphone: Microphone? = nil, preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.awake = awake ?? KeepAwake(defaults: .standard)
        self.colors = colors ?? ColorPicker(defaults: .standard)
        self.microphone = microphone ?? Microphone(defaults: .standard)
    }

    var compact: CompactItem? {
        awake.timeLeft.map { CompactItem(activity: .tools, symbol: "cup.and.saucer.fill", tint: Theme.orange, text: $0, progress: awake.fractionLeft) }
    }

    func start() { awake.start() }

    func stop() {
        setVisible(false)
        awake.stop()
    }

    func setVisible(_ visible: Bool) {
        microphone.setVisible(visible)
        if !visible { colors.release() }
    }

    func loadDemo() {
        awake.loadDemo()
        colors.loadDemo()
        microphone.loadDemo()
    }
}
