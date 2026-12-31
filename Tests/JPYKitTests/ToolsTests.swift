import AppKit
import Testing
@testable import JPYKit

private final class FakePower: PowerAsserting {
    var live: [UInt32: Bool] = [:]
    var created: UInt32 = 0
    var refuses = false

    func create(keepsDisplayOn: Bool) -> UInt32? {
        guard !refuses else { return nil }
        created += 1
        live[created] = keepsDisplayOn
        return created
    }

    func release(_ id: UInt32) { live[id] = nil }
}

private final class FakeDevice: InputDevice {
    let id: String
    var name: String { id }
    var mute: Bool?
    var volume: Float?

    init(_ id: String, mute: Bool? = nil, volume: Float? = nil) { (self.id, self.mute, self.volume) = (id, mute, volume) }
    func setMute(_ muted: Bool) { mute = muted }
    func setVolume(_ volume: Float) { self.volume = volume }
}

@MainActor private final class FakeInputs: AudioInputs {
    var current: (any InputDevice)? { didSet { onChange?() } }
    var all: [any InputDevice]
    var refuses = false
    var onChange: (@MainActor () -> Void)?
    init(_ device: FakeDevice?, others: FakeDevice...) { (current, all) = (device, [device].compactMap { $0 } + others) }
    func select(_ id: String) -> Bool {
        guard !refuses, let next = all.first(where: { $0.id == id }) else { return false }
        current = next
        return true
    }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

@MainActor private final class FakeBattery: BatteryReading {
    var charge: Int? { didSet { onChange?() } }
    var onChange: (@MainActor () -> Void)?
    var isPluggedIn: Bool { charge == nil }
    init(_ charge: Int?) { self.charge = charge }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

@MainActor private final class FakeApps: RunningApps {
    var all: [RunningApp] { didSet { onChange?() } }
    var onChange: (@MainActor () -> Void)?
    init(_ names: String...) { all = names.enumerated().map { RunningApp(id: pid_t($0.offset + 1), name: $0.element) } }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

@MainActor private final class FakeOutputs: AudioOutputs {
    var all: [OutputDevice]
    var current: UInt32? { didSet { onChange?() } }
    var refuses = false
    var onChange: (@MainActor () -> Void)?
    init(_ names: String...) {
        all = names.enumerated().map { OutputDevice(id: UInt32($0.offset + 1), name: $0.element) }
        current = all.first?.id
    }
    func select(_ id: UInt32) -> Bool {
        guard !refuses else { return false }
        current = id
        return true
    }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

private final class FakeDisks: DiskAccess, @unchecked Sendable {
    var mounted: [Disk]
    var stuck: Set<String> = []
    /// Volumes that leave together.
    var together: Set<String> = []
    var asked: [String] = []
    init(_ names: String...) { mounted = names.map { Disk(url: URL(filePath: "/Volumes/\($0)"), name: $0) } }
    func ejectable() -> [Disk] { mounted }
    func eject(_ disk: Disk) async throws {
        asked.append(disk.name)
        if stuck.contains(disk.name) { throw CocoaError(.fileWriteUnknown) }
        mounted.removeAll { $0 == disk || together.contains(disk.name) && together.contains($0.name) }
    }
}

@MainActor private final class FakeSwitch: SwitchAccess {
    var isOn: Bool?
    var isStuck = false
    var onChange: (@MainActor () -> Void)?
    init(_ isOn: Bool?) { self.isOn = isOn }
    func set(_ isOn: Bool) { if !isStuck { self.isOn = isOn } }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

@MainActor @Suite struct ToolsTests {
    // MARK: Keep awake

    @Test func anotherSetupDoesNotLetTheMacSleep() {
        let preferences = Preferences(defaults: nil), power = FakePower()
        (preferences.values.pages, preferences.values.pinned, preferences.values.compactOrder) = ([], [.tools], [])
        preferences.values.clipboardShortcut = nil
        let awake = KeepAwake(power: power, battery: FakeBattery(nil), running: FakeApps(), defaults: nil)
        let tools = ToolsModel(awake: awake, colors: ColorPicker(defaults: nil, sample: { _ in }, write: { _ in }),
                               microphone: Microphone(inputs: FakeInputs(nil), defaults: nil), preferences: preferences)
        let services = Services(preferences: preferences, tools: tools)
        services.syncRunning()
        awake.turnOn(.twoHours)
        preferences.values.pinned = []
        services.syncRunning()
        #expect(power.live.count == 1 && awake.session != nil)
        awake.turnOff()
        services.leave(.tools)
        #expect(!services.isVisiting(.tools))
    }

    @Test func onlyOneAssertionLives() {
        let power = FakePower(), awake = KeepAwake(power: power, defaults: nil)
        awake.turnOn(.half)
        #expect(power.live == [1: false])
        #expect(awake.timeLeft == "30m")
        awake.turnOn(.twoHours)
        #expect(awake.timeLeft == "2h")
        awake.setKeepsDisplayOn(true)
        #expect(Array(power.live.values) == [true])
        awake.turnOff()
        awake.turnOff()
        #expect(power.live.isEmpty && awake.timeLeft == nil)
        awake.turnOn(.endless)
        #expect(awake.timeLeft == "On" && awake.fractionLeft == nil)
        awake.stop()
        #expect(power.live.isEmpty)
    }

    @Test func releasesWhenTimeIsUp() async throws {
        let power = FakePower(), awake = KeepAwake(power: power, defaults: nil)
        awake.begin(.init(span: .half, end: Date() + 0.1))
        #expect(power.live.count == 1)
        try await eventually("ends") { awake.session == nil }
        #expect(power.live.isEmpty)
    }

    @Test func releasesOnQuit() {
        let power = FakePower(), awake = KeepAwake(power: power, defaults: nil)
        awake.start()
        awake.turnOn(.endless)
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)
        #expect(power.live.isEmpty)
        awake.stop()
    }

    @Test func refusalIsShownNotHidden() {
        let power = FakePower(), awake = KeepAwake(power: power, defaults: nil)
        power.refuses = true
        awake.turnOn(.hour)
        #expect(awake.wasRefused && awake.session == nil)
        power.refuses = false
        awake.turnOn(.hour)
        #expect(!awake.wasRefused)
        awake.stop()
    }

    @Test func timeLeftText() {
        #expect(KeepAwake.text(4800) == "1h 20m")
        #expect(KeepAwake.text(3600) == "1h")
        #expect(KeepAwake.text(3599) == "1h")
        #expect(KeepAwake.text(20) == "1m")
    }

    @Test func staysAwakeWhileAnAppRuns() {
        let power = FakePower(), apps = FakeApps("Export", "Safari")
        let awake = KeepAwake(power: power, battery: FakeBattery(nil), running: apps, defaults: nil)
        #expect(apps.onChange == nil)
        awake.setVisible(true)
        #expect(awake.apps.map(\.name) == ["Export", "Safari"])
        awake.turnOn(while: .app(apps.all[0]))
        awake.setVisible(false)
        #expect(power.live.count == 1 && awake.timeLeft == "On" && awake.session?.reason?.text == "While Export runs")
        apps.all.removeLast()
        #expect(awake.session != nil)
        let gone = apps.all.removeFirst()
        #expect(power.live.isEmpty && awake.session == nil && apps.onChange == nil)
        // It is not there any more, so it could never end.
        awake.turnOn(while: .app(gone))
        #expect(power.live.isEmpty && awake.session == nil)
    }

    @Test func staysAwakeWhilePluggedIn() {
        let power = FakePower(), battery = FakeBattery(nil), awake = KeepAwake(power: power, battery: battery, running: FakeApps(), defaults: nil)
        awake.turnOn(while: .plugged)
        #expect(power.live.count == 1 && battery.onChange != nil)
        battery.charge = 80
        #expect(power.live.isEmpty && awake.trouble == nil && battery.onChange == nil)
        awake.turnOn(while: .plugged)
        #expect(awake.session == nil)
        // A time replaces a reason.
        battery.charge = nil
        awake.turnOn(while: .plugged)
        awake.turnOn(.hour)
        battery.charge = 80
        #expect(awake.session?.reason == nil && power.live.count == 1)
        awake.stop()
    }

    // MARK: Sound output

    @Test func outputShowsWhatTheMacUses() {
        let outputs = FakeOutputs("Speakers", "Buds"), output = SoundOutput(outputs: outputs)
        output.setVisible(true)
        output.select(output.others[0])
        #expect(outputs.current == 2 && output.name == "Buds")
        output.select(output.others[0])
        #expect(outputs.current == 1 && output.name == "Speakers")
        outputs.refuses = true
        output.select(output.others[0])
        #expect(output.current?.name == "Speakers" && output.name == "Cannot use Buds")
        // Changed elsewhere.
        outputs.current = 2
        #expect(output.name == "Buds")
        outputs.all.removeLast()
        outputs.current = nil
        #expect(output.name == "No output" && output.current == nil)
        output.setVisible(false)
        #expect(outputs.onChange == nil)
    }

    // MARK: Colours

    @Test func contrastFollowsTheGuidelines() {
        func grey(_ byte: Double) -> PickedColor { PickedColor(red: byte / 255, green: byte / 255, blue: byte / 255) }
        #expect(abs(grey(0).contrast(with: grey(255)) - 21) < 0.001)
        #expect(grey(9).contrast(with: grey(9)) == 1)
        // The well-known pair on either side of the line for text.
        let passes = ContrastGrade(ratio: grey(255).contrast(with: grey(118))), fails = ContrastGrade(ratio: grey(119).contrast(with: grey(255)))
        #expect(passes.verdict == "Fine for text" && fails.verdict == "Large text only")
        #expect(fails.number == 4.4.formatted(.number.precision(.fractionLength(1))))
        let picker = ColorPicker(defaults: nil, sample: { _ in }, write: { _ in })
        picker.add(grey(0))
        #expect(picker.contrast == nil)
        picker.add(grey(255))
        #expect(picker.contrast?.verdict == "Easy to read")
    }

    private let orange = PickedColor(red: 1, green: 159 / 255, blue: 46 / 255)

    @Test func formats() {
        #expect(ColorFormat.allCases.map(orange.text) == ["#FF9F2E", "rgb(255, 159, 46)", "hsl(32, 100%, 59%)", "Color(red: 1.000, green: 0.624, blue: 0.180)"])
    }

    @Test(arguments: [(0.0, 0.0, 0.0, "hsl(0, 0%, 0%)"), (1.0, 1.0, 1.0, "hsl(0, 0%, 100%)"), (0.5, 0.5, 0.5, "hsl(0, 0%, 50%)"),
                      (0.0, 0.0, 1.0, "hsl(240, 100%, 50%)"), (1.0, 0.0, 0.5, "hsl(330, 100%, 50%)"), (1.0, 0.0, 0.001, "hsl(0, 100%, 50%)")])
    func hslEdges(red: Double, green: Double, blue: Double, text: String) {
        #expect(PickedColor(red: red, green: green, blue: blue).text(in: .hsl) == text)
    }

    @Test func readsColoursFromOtherSpaces() {
        let color = PickedColor(NSColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1))
        #expect(color?.text(in: .hex).hasPrefix("#FF") == true)
        #expect(PickedColor(NSColor(white: 0.5, alpha: 1)) != nil)
    }

    @Test func holdIsGivenBackOnceHoweverItEnds() {
        var finish: (@MainActor (NSColor?) -> Void)?
        var written: [String] = []
        let state = NotchState()
        let picker = ColorPicker(defaults: nil, sample: { finish = $0 }, write: { written.append($0) })

        picker.pick(holding: state)
        picker.pick(holding: state)
        #expect(state.holds == 1)
        finish?(nil)
        #expect(state.holds == 0 && written.isEmpty && !picker.isPicking)

        picker.pick(holding: state)
        picker.release()
        #expect(state.holds == 0)
        finish?(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        #expect(state.holds == 0)
        #expect(written == ["#FF0000"])
    }

    @Test func keepsTheLastFewWithoutRepeats() {
        let defaults = MemoryDefaults()
        let picker = ColorPicker(defaults: defaults, sample: { _ in }, write: { _ in })
        for step in 0..<9 { picker.add(PickedColor(red: Double(step) / 10, green: 0, blue: 0)) }
        picker.add(PickedColor(red: 0.5, green: 0, blue: 0))
        #expect(picker.saved.colors.map(\.red) == [0.5, 0.8, 0.7, 0.6, 0.4, 0.3])
        picker.nextFormat()
        let again = ColorPicker(defaults: defaults, sample: { _ in }, write: { _ in })
        #expect(again.saved == picker.saved && again.saved.format == .rgb)
    }

    // MARK: Microphone

    private func microphone(_ device: FakeDevice?, defaults: UserDefaults? = nil) -> (Microphone, FakeInputs) {
        let inputs = FakeInputs(device), microphone = Microphone(inputs: inputs, defaults: defaults)
        microphone.setVisible(true)
        return (microphone, inputs)
    }

    @Test func usesTheRealMuteWhenThereIsOne() {
        let device = FakeDevice("Built-in", mute: false, volume: 0.8)
        let (microphone, _) = microphone(device)
        microphone.toggle()
        #expect(device.mute == true && device.volume == 0.8)
        #expect(microphone.status == .ready(name: "Built-in", isMuted: true))
    }

    @Test func fallsBackToVolumeAndRestoresIt() {
        let device = FakeDevice("USB", volume: 0.7), defaults = MemoryDefaults()
        microphone(device, defaults: defaults).0.toggle()
        #expect(device.volume == 0)
        // Even after a relaunch.
        let (later, _) = microphone(device, defaults: defaults)
        #expect(later.status == .ready(name: "USB", isMuted: true))
        later.toggle()
        #expect(device.volume == 0.7)
    }

    @Test func silentInputFromElsewhereStillComesBack() {
        let device = FakeDevice("USB", volume: 0)
        microphone(device).0.toggle()
        #expect(device.volume == Microphone.fallbackLevel)
    }

    @Test func followsChangesMadeElsewhere() {
        let device = FakeDevice("Built-in", mute: false)
        let (microphone, inputs) = microphone(device)
        device.mute = true
        inputs.onChange?()
        #expect(microphone.status == .ready(name: "Built-in", isMuted: true))
        inputs.current = FakeDevice("HDMI")
        #expect(microphone.status == .fixed(name: "HDMI"))
        inputs.current = nil
        #expect(microphone.status == .none)
        microphone.toggle()
        microphone.setVisible(false)
        #expect(inputs.onChange == nil)
    }

    @Test func choosesTheMicrophoneAndShowsWhatTheMacUses() {
        let inputs = FakeInputs(FakeDevice("Built-in", mute: false), others: FakeDevice("Buds", mute: true)), microphone = Microphone(inputs: inputs, defaults: nil)
        microphone.setVisible(true)
        #expect(microphone.choices.map(\.name) == ["Built-in", "Buds"] && microphone.current?.name == "Built-in")
        microphone.select(microphone.choices[1])
        #expect(inputs.current?.id == "Buds" && microphone.status == .ready(name: "Buds", isMuted: true))
        inputs.refuses = true
        microphone.select(microphone.choices[0])
        #expect(microphone.current?.name == "Buds" && microphone.refused?.name == "Built-in", "It never shows what was only asked for")
        inputs.current = inputs.all[0]
        #expect(microphone.refused == nil && microphone.current?.name == "Built-in")
        inputs.current = nil
        #expect(microphone.current == nil)
        microphone.setVisible(false)
        #expect(inputs.onChange == nil)
    }

    // MARK: All together

    @Test func demoLeavesTheMacAlone() {
        let power = FakePower(), defaults = MemoryDefaults(), device = FakeDevice("Real", mute: false)
        let model = ToolsModel(awake: KeepAwake(power: power, defaults: defaults), colors: ColorPicker(defaults: defaults, sample: { _ in }, write: { _ in }),
                               microphone: Microphone(inputs: FakeInputs(device), defaults: defaults))
        model.loadDemo()
        #expect(model.compact?.text == "1h 20m")
        model.awake.turnOn(.half)
        model.awake.setKeepsDisplayOn(false)
        model.colors.nextFormat()
        model.microphone.toggle()
        #expect(power.created == 0 && defaults.stored.isEmpty && device.mute == false)
        model.stop()
        #expect(model.compact == nil)
    }
    // MARK: Options

    private func model(_ awake: KeepAwake, inputs: FakeInputs, disks: FakeDisks = FakeDisks()) -> ToolsModel {
        ToolsModel(awake: awake, colors: ColorPicker(defaults: nil, sample: { _ in }, write: { _ in }),
                   microphone: Microphone(inputs: inputs, defaults: nil), output: SoundOutput(outputs: FakeOutputs("Speakers")), ejector: DiskEjector(access: disks),
                   plainText: PlainText(pasteboard: .withUniqueName()), darkMode: FakeSwitch(false), desktopIcons: FakeSwitch(false), preferences: Preferences(defaults: nil))
    }

    @Test func aSwitchShowsWhatMacOSSays() {
        let access = FakeSwitch(false), model = MacSwitch(access)
        #expect(model.isOn == nil && access.onChange == nil)
        model.setVisible(true)
        #expect(model.isOn == false)
        access.isOn = true
        access.onChange?()
        #expect(model.isOn == true)
        #expect(model.toggle() == false && access.isOn == false)
        access.isStuck = true
        #expect(model.toggle() == false && model.isOn == false, "Refused, so it does not pretend.")
        access.isOn = nil
        #expect(model.toggle() == nil)
        model.setVisible(false)
        #expect(access.onChange == nil)
        #expect(HiddenDesktopIcons.key(stageManager: true) != HiddenDesktopIcons.key(stageManager: false))
    }

    /// Writing it would do nothing, and the button would look broken.
    @Test func aSettingTheCompanyManagesIsNotOffered() {
        #expect(HiddenDesktopIcons(isManaged: { _ in true }).isOn == nil)
        #expect(HiddenDesktopIcons(isManaged: { _ in false }).isOn != nil)
        #expect(MacSwitch(HiddenDesktopIcons(isManaged: { _ in true })).toggle() == nil)
    }

    @Test func noMoreToolsThanFit() {
        var options = ToolsOptions()
        ToolsOptions.Tool.allCases.forEach { options.set($0, shown: true) }
        #expect(options.tools.count == ToolsOptions.limit && ToolsOptions.Tool.allCases.count > ToolsOptions.limit)
        options.tools = ToolsOptions.Tool.allCases
        #expect(options.shown.count == ToolsOptions.limit)
    }

    @Test func savedOptionsFromBeforeStillLoad() {
        let values = Preferences.decode(Data(#"{"notchHeightAdjustment":3,"toolsOptions":{"tools":["plainText","awake"]}}"#.utf8))
        #expect(values.toolsOptions.tools == [.plainText, .awake] && values.toolsOptions.awakeSpan == .hour)
        #expect(Preferences.decode(Data(#"{"toolsOptions":{}}"#.utf8)).toolsOptions == ToolsOptions())
    }

    @Test func oneToolAlwaysStays() {
        var options = ToolsOptions()
        options.set(.disks, shown: true)
        options.set(.disks, shown: true)
        options.move(.disks, by: -1)
        options.move(.awake, by: -1)
        #expect(options.tools == [.awake, .color, .disks, .microphone])
        ToolsOptions.Tool.allCases.forEach { options.set($0, shown: false) }
        #expect(options.tools.count == 1)
    }

    @Test func aLockedMacMaySleepAndTheSessionGoesOnAfter() {
        let power = FakePower(), center = NotificationCenter()
        let awake = KeepAwake(power: power, battery: FakeBattery(nil), running: FakeApps(), defaults: nil, center: center)
        func lock(_ locks: Bool) { center.post(name: locks ? KeepAwake.locked : KeepAwake.unlocked, object: nil) }
        awake.turnOn(.endless)
        lock(true)
        #expect(power.live.count == 1, "A download goes on, unless told otherwise")
        lock(false)
        awake.sleepsWhileLocked = true
        lock(true)
        #expect(power.live.isEmpty && awake.session != nil)
        awake.setKeepsDisplayOn(true)
        #expect(power.live.isEmpty, "Nor does another choice wake it")
        lock(false)
        #expect(power.live.count == 1 && awake.session?.span == .endless)
        lock(true)
        awake.sleepsWhileLocked = false
        #expect(power.live.count == 1)
        awake.sleepsWhileLocked = true
        lock(true)
        awake.turnOff()
        lock(false)
        #expect(power.live.isEmpty && awake.session == nil)
    }

    @Test func lowBatteryEndsKeepAwake() {
        let power = FakePower(), battery = FakeBattery(40), awake = KeepAwake(power: power, battery: battery, defaults: nil)
        awake.batteryFloor = 20
        #expect(battery.onChange == nil)
        awake.turnOn(.endless)
        battery.charge = 20
        #expect(awake.session != nil)
        battery.charge = 19
        #expect(power.live.isEmpty && awake.trouble == "Battery low" && battery.onChange == nil)
        awake.turnOn(.hour)
        #expect(awake.session == nil && awake.stoppedByBattery)
        // Plugged in.
        battery.charge = nil
        awake.turnOn(.hour)
        #expect(awake.session != nil && awake.trouble == nil)
        awake.batteryFloor = 0
        #expect(battery.onChange == nil && awake.session != nil)
        battery.charge = 3
        awake.batteryFloor = 10
        #expect(awake.session == nil)
        awake.stop()
    }

    @Test func worksOnlyForWhatIsShown() async throws {
        let power = FakePower(), inputs = FakeInputs(FakeDevice("Built-in", mute: false))
        let model = model(KeepAwake(power: power, battery: FakeBattery(nil), defaults: nil), inputs: inputs)
        model.start()
        #expect(!model.awake.showsTime && inputs.onChange == nil)
        model.preferences.values.compactOrder = [.tools]
        try await eventually("shows while closed") { model.awake.showsTime }
        model.preferences.values.compactOrder = []
        try await eventually("rests again") { !model.awake.showsTime }
        model.setVisible(true)
        #expect(model.awake.showsTime && inputs.onChange != nil)
        model.awake.turnOn(.endless)
        model.preferences.values.toolsOptions.tools = [.color]
        try await eventually("a hidden tool stops") { inputs.onChange == nil && model.awake.session == nil }
        #expect(power.live.isEmpty)
        model.stop()
    }

    @Test func staysAwakeUntilATimeOfDay() async throws {
        let power = FakePower(), awake = KeepAwake(power: power, battery: FakeBattery(nil), defaults: nil), end = Date() + 5400
        awake.turnOn(until: end)
        #expect(awake.session == .init(end: end, length: awake.session?.length) && awake.ending == "Until \(KeepAwake.time(end))")
        #expect(awake.timeLeft == "1h 30m" && (awake.fractionLeft ?? 0) > 0.99)
        awake.turnOn(.hour)
        #expect(awake.ending == nil && power.live.count == 1)
        awake.turnOn(until: Date() - 1)
        #expect(awake.session?.span == .hour, "A time that is over changes nothing")
        awake.turnOn(until: Date() + 0.1)
        try await eventually("ends") { awake.session == nil && power.live.isEmpty }
    }

    @Test func theHoursToChooseAreFullAndInOrder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        // The night the clocks go forward, so there is no two o'clock.
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 28, hour: 22, minute: 40)))
        let hours = KeepAwake.hours(after: now, calendar: calendar)
        #expect(hours.count == 12 && hours.map { calendar.component(.hour, from: $0) }.prefix(5) == [23, 0, 1, 3, 4])
        #expect(hours.allSatisfy { calendar.component(.minute, from: $0) == 0 } && hours == hours.sorted())
    }

    @Test func endsOnTimeWithoutShowingIt() async throws {
        let awake = KeepAwake(power: FakePower(), battery: FakeBattery(nil), defaults: nil)
        awake.begin(.init(span: .half, end: Date() + 0.1))
        #expect(!awake.showsTime)
        try await eventually("ends") { awake.session == nil }
    }

    // MARK: Disks

    @Test func ejectsEverythingAndNamesWhatIsBusy() async throws {
        let access = FakeDisks("Backup", "Camera", "Part 1", "Part 2"), ejector = DiskEjector(access: access)
        access.stuck = ["Camera"]
        access.together = ["Part 1", "Part 2"]
        ejector.setVisible(true)
        try await eventually("lists") { ejector.disks.count == 4 }
        #expect(ejector.detail == "4 disks")
        ejector.ejectAll()
        ejector.ejectAll()
        try await eventually("finishes") { !ejector.isEjecting }
        #expect(access.asked == ["Backup", "Camera", "Part 1"])
        #expect(ejector.disks.map(\.name) == ["Camera"] && ejector.detail == "Camera in use")
        ejector.setVisible(false)
        #expect(ejector.busy.isEmpty)
    }

    // MARK: Plain text

    @Test func plainTextKeepsOnlyTheWords() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func copy(_ types: [NSPasteboard.PasteboardType]) {
            board.clearContents()
            types.forEach { board.setString("Hello", forType: $0) }
        }
        #expect(PlainText.clean(board) == .noText)
        copy([.html, .string])
        #expect(PlainText.clean(board) == .cleaned)
        #expect(board.string(forType: .string) == "Hello" && board.string(forType: .html) == nil)
        #expect(PlainText.clean(board) == .alreadyPlain)
        for mark in ["org.nspasteboard.ConcealedType", "org.nspasteboard.AutoGeneratedType", "com.agilebits.onepassword", "public.file-url"] {
            copy([.html, .string, .init(mark)])
            #expect(PlainText.clean(board) == .noText)
            #expect(board.string(forType: .html) == "Hello")
        }
        // A copy from jpy's own history is no secret.
        copy([.html, .string, Paster.ownType])
        #expect(PlainText.clean(board) == .cleaned)
    }
}
