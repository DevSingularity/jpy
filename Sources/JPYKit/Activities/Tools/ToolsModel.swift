import Foundation
import Observation

@MainActor @Observable
final class ToolsModel: ActivityModel {
    let preferences: Preferences
    let awake: KeepAwake
    let colors: ColorPicker
    let microphone: Microphone
    let output: SoundOutput
    let ejector: DiskEjector
    let plainText: PlainText

    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var watch: ChoiceWatch<Choices>?

    private struct Choices: Equatable {
        var showsClosed: Bool
        var options: ToolsOptions
    }

    init(awake: KeepAwake? = nil, colors: ColorPicker? = nil, microphone: Microphone? = nil, output: SoundOutput? = nil, ejector: DiskEjector? = nil,
         plainText: PlainText? = nil, preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.awake = awake ?? KeepAwake(defaults: .standard)
        self.colors = colors ?? ColorPicker(defaults: .standard)
        self.microphone = microphone ?? Microphone(defaults: .standard)
        self.output = output ?? SoundOutput()
        self.ejector = ejector ?? DiskEjector()
        self.plainText = plainText ?? PlainText()
    }

    var options: ToolsOptions { preferences.values.toolsOptions }

    var compact: CompactItem? {
        awake.timeLeft.map { CompactItem(activity: .tools, symbol: "cup.and.saucer.fill", tint: Theme.orange, text: $0, progress: awake.fractionLeft, spoken: awake.spokenLeft) }
    }

    func start() {
        awake.start()
        watch = ChoiceWatch { [preferences] in
            Choices(showsClosed: preferences.values.showsWhileClosed(.tools), options: preferences.values.toolsOptions)
        } onChange: { [weak self] _ in self?.apply() }
    }

    func stop() {
        watch = nil
        setVisible(false)
        awake.stop()
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        apply()
        if !visible { colors.release() }
    }

    private func apply() {
        microphone.setVisible(isVisible && options.tools.contains(.microphone))
        output.setVisible(isVisible && options.tools.contains(.output))
        awake.setVisible(isVisible && options.tools.contains(.awake))
        ejector.setVisible(isVisible && options.tools.contains(.disks))
        awake.batteryFloor = options.batteryFloor
        awake.showsTime = isVisible || watch != nil && preferences.values.showsWhileClosed(.tools)
        // Without its row there would be no way to turn it off.
        if !options.tools.contains(.awake) { awake.turnOff() }
    }

    func loadDemo() {
        awake.loadDemo()
        colors.loadDemo()
        microphone.loadDemo()
        output.loadDemo()
        ejector.loadDemo()
        plainText.loadDemo()
    }
}
