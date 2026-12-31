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
    let darkMode: MacSwitch
    let desktopIcons: MacSwitch
    let keyboard: KeyboardLock
    /// Goes on when Tools is closed or taken out, because Search uses it too.
    let shortcuts: AppleShortcuts

    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var watch: ChoiceWatch<Choices>?

    private struct Choices: Equatable {
        var showsClosed: Bool
        var options: ToolsOptions
    }

    init(awake: KeepAwake? = nil, colors: ColorPicker? = nil, microphone: Microphone? = nil, output: SoundOutput? = nil, ejector: DiskEjector? = nil,
         plainText: PlainText? = nil, darkMode: any SwitchAccess = DarkAppearance(), desktopIcons: any SwitchAccess = HiddenDesktopIcons(),
         keyboard: KeyboardLock? = nil, shortcuts: AppleShortcuts? = nil, preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.awake = awake ?? KeepAwake(defaults: .standard)
        self.colors = colors ?? ColorPicker(defaults: .standard)
        self.microphone = microphone ?? Microphone(defaults: .standard)
        self.output = output ?? SoundOutput()
        self.ejector = ejector ?? DiskEjector()
        self.plainText = plainText ?? PlainText()
        self.darkMode = MacSwitch(darkMode)
        self.desktopIcons = MacSwitch(desktopIcons)
        self.keyboard = keyboard ?? KeyboardLock()
        self.shortcuts = shortcuts ?? AppleShortcuts()
        self.shortcuts.wasRead = { [weak self] in self?.renameButtons() }
    }

    var options: ToolsOptions { preferences.values.toolsOptions }

    var compact: CompactItem? {
        awake.timeLeft.map { CompactItem(activity: .tools, symbol: "cup.and.saucer.fill", tint: Theme.orange, text: $0, progress: awake.fractionLeft, spoken: awake.spokenLeft) }
    }

    /// Somebody may have given one another name in the Shortcuts app.
    private func renameButtons() {
        let names = Dictionary(uniqueKeysWithValues: shortcuts.all.map { ($0.id, $0) }), renamed = options.shortcuts.map { names[$0.id] ?? $0 }
        if renamed != options.shortcuts { preferences.values.toolsOptions.shortcuts = renamed }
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
        keyboard.unlock()
    }

    func escape() -> Bool {
        guard keyboard.trouble != nil else { return false }
        keyboard.dismissTrouble()
        return true
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        apply()
        if visible { keyboard.look() } else { colors.release(); shortcuts.forgetResults() }
    }

    private func apply() {
        let tools = isVisible ? options.shown : []
        microphone.setVisible(tools.contains(.microphone))
        output.setVisible(tools.contains(.output))
        awake.setVisible(tools.contains(.awake))
        ejector.setVisible(tools.contains(.disks))
        darkMode.setVisible(tools.contains(.darkMode))
        desktopIcons.setVisible(tools.contains(.desktopIcons))
        awake.batteryFloor = options.batteryFloor
        awake.sleepsWhileLocked = options.sleepsWhileLocked
        awake.showsTime = isVisible || watch != nil && preferences.values.showsWhileClosed(.tools)
        // Without its row there would be no way to turn it off.
        if !options.shown.contains(.awake) { awake.turnOff() }
    }

    func loadDemo() {
        awake.loadDemo()
        colors.loadDemo()
        microphone.loadDemo()
        output.loadDemo()
        ejector.loadDemo()
        plainText.loadDemo()
        darkMode.loadDemo(isOn: true)
        desktopIcons.loadDemo(isOn: false)
        keyboard.loadDemo()
        shortcuts.loadDemo()
    }
}
