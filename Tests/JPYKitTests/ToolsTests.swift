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
    var onChange: (@MainActor () -> Void)?
    init(_ device: FakeDevice?) { current = device }
    func listen(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stopListening() { onChange = nil }
}

/// Never touches disk.
private final class MemoryDefaults: UserDefaults {
    var stored: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { stored[key] }
    override func data(forKey key: String) -> Data? { stored[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { stored[key] = value }
    override func set(_ value: Bool, forKey key: String) { stored[key] = value }
}

@MainActor @Suite struct ToolsTests {
    // MARK: Keep awake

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
        try await Task.sleep(for: .milliseconds(500))
        #expect(power.live.isEmpty && awake.session == nil)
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

    // MARK: Colours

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
}
