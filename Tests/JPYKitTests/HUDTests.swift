import Foundation
import SwiftUI
import Testing
@testable import JPYKit

struct HUDTests {
    @Test func decodesMediaKeyDownRepeatAndUp() {
        let volumeUp = MediaKey(subtype: 8, data: 0x0000_0a00)
        #expect(volumeUp?.key == .volumeUp)
        #expect(volumeUp?.isDown == true)
        #expect(volumeUp?.isRepeat == false)

        let brightnessDown = MediaKey(subtype: 8, data: 0x0003_0a01)
        #expect(brightnessDown?.key == .brightnessDown)
        #expect(brightnessDown?.isDown == true)
        #expect(brightnessDown?.isRepeat == true)

        let muteRelease = MediaKey(subtype: 8, data: 0x0007_0b00)
        #expect(muteRelease?.key == .mute)
        #expect(muteRelease?.isDown == false)
    }

    @Test func ignoresOtherSystemDefinedEvents() {
        #expect(MediaKey(subtype: 7, data: 0x0000_0a00) == nil)
        #expect(MediaKey(subtype: 8, data: 0x0000_0000) == nil)
        #expect(MediaKey(subtype: 8, data: 0x0010_0a00) == nil) // Play/pause.
        #expect(MediaKey(subtype: 8, data: 0x0015_0a00) == nil) // Keyboard backlight.
    }

    @Test func stepsVolumeOnTheGridAndClampsAtTheLimits() {
        #expect(MediaKey.steppedLevel(0.5, up: true, fine: false) == 9.0 / 16)
        #expect(MediaKey.steppedLevel(0.5, up: false, fine: false) == 7.0 / 16)
        #expect(MediaKey.steppedLevel(0.5, up: true, fine: true) == 33.0 / 64)
        #expect(MediaKey.steppedLevel(0.5, up: false, fine: true) == 31.0 / 64)
        #expect(MediaKey.steppedLevel(0.53, up: true, fine: false) == 9.0 / 16)
        #expect(MediaKey.steppedLevel(0.53, up: false, fine: false) == 0.5)
        #expect(MediaKey.steppedLevel(0, up: false, fine: false) == 0)
        #expect(MediaKey.steppedLevel(1, up: true, fine: true) == 1)
    }

    @Test func volumeSymbolReflectsLevelAndMute() {
        #expect(AudioState(level: 1, isMuted: true).symbol == "speaker.slash.fill")
        #expect(AudioState(level: 0, isMuted: false).symbol == "speaker.fill")
        #expect(AudioState(level: 0.25, isMuted: false).symbol == "speaker.wave.1.fill")
        #expect(AudioState(level: 0.5, isMuted: false).symbol == "speaker.wave.2.fill")
        #expect(AudioState(level: 1, isMuted: false).symbol == "speaker.wave.3.fill")
    }

    @Test @MainActor func brightnessFiltersAmbientDrift() {
        #expect(!DisplayBrightness.isClearStep(from: 0.493, to: 0.5))
        #expect(!DisplayBrightness.isClearStep(from: 0.5, to: 0.58))
        #expect(DisplayBrightness.isClearStep(from: 0.5, to: 0.5625))
        #expect(DisplayBrightness.isClearStep(from: 0.125, to: 0))
    }

    @Test func preservesExistingAlertPreferencesAndAppliesNewDefaults() throws {
        let saved = try #require("""
        {"showsHUD":false,"showsChargingHUD":false,"replacesSystemHUD":true,"hudOptions":{"volume":false}}
        """.data(using: .utf8))
        var values = Preferences.decode(saved)
        #expect(!values.showsHUD)
        #expect(!values.showsChargingHUD)
        #expect(values.replacesSystemHUD)
        #expect(!values.hudOptions.volume)
        #expect(values.hudOptions.brightness)
        #expect(values.hudOptions.duration == .standard)

        values.hudOptions.style = .number
        values.hudOptions.batteryThreshold = 27
        let encoded = try #require(Preferences.encode(values))
        #expect(Preferences.decode(encoded).hudOptions == values.hudOptions)
    }

    @Test @MainActor func numberOnlyKeepsTheFullValueAndTheDurationIsAdjustable() throws {
        let event = try #require(HardwareMonitor.demoEvents.first?.1)
        #expect(HUDStyle.bar.apply(to: event).level == 1)
        #expect(HUDStyle.number.apply(to: event).level == nil)
        #expect(HUDStyle.number.apply(to: event).text == "100")
        #expect(HUDDuration.short.seconds < HUDDuration.standard.seconds)
        #expect(HUDDuration.standard.seconds < HUDDuration.long.seconds)
    }

    @Test func lowBatteryTriggersWhenCrossingTheChosenLevelWhileDischarging() {
        func power(_ level: Double, plugged: Bool = false) -> PowerReading {
            PowerReading(battery: BatteryStatus(level: level, isCharging: plugged), isPluggedIn: plugged)
        }
        #expect(power(0.25).justReachedLowBattery(from: power(0.26), threshold: 0.25))
        #expect(!power(0.23).justReachedLowBattery(from: power(0.24), threshold: 0.25))
        #expect(!power(0.25, plugged: true).justReachedLowBattery(from: power(0.26), threshold: 0.25))
        #expect(power(0.15).justReachedLowBattery(from: power(0.15, plugged: true), threshold: 0.25))
    }

    // MARK: Charger

    private let source: [String: Any] = ["Type": "InternalBattery", "Current Capacity": 64, "Max Capacity": 100, "Power Source State": "AC Power", "Is Charging": true]
    private let noon = Date(timeIntervalSinceReferenceDate: 800_000_100)

    @Test func readsWhatMacOSKnowsAboutTheCharger() throws {
        func minutes(_ value: Any?, _ change: [String: Any] = [:]) throws -> Date? {
            var details = source.merging(change) { $1 }
            details["Time to Full Charge"] = value
            return try #require(PowerReading(details, at: noon)).charger.fullAt
        }
        let full = try #require(try minutes(83))
        #expect((83 * 60..<88 * 60).contains(full.timeIntervalSince(noon)) && full.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 300) == 0)
        for unknown in [nil, -1, 0, 65_535, "83"] as [Any?] { #expect(try minutes(unknown) == nil) }
        #expect(try minutes(83, ["Is Charging": false]) == nil, "Held at 80%")
        #expect(try minutes(83, ["Power Source State": "Battery Power"]) == nil)
        #expect(PowerReading(source.merging(["Type": "UPS"]) { $1 }, at: noon) == nil && PowerReading([:], at: noon) == nil)
        #expect(PowerReading.watts(["Watts": 68]) == 68)
        for wrong in [["Watts": 0], ["Watts": -4], ["Watts": 90_000], ["Watts": "68"], [:]] as [[String: Any]] { #expect(PowerReading.watts(wrong) == nil) }
    }

    @MainActor @Test func saysOnlyTheKnownParts() throws {
        let zone = try #require(TimeZone(identifier: "Europe/Berlin")), at = Date(timeIntervalSince1970: 1_791_996_600)
        func text(_ watts: Int?, _ full: Date?, _ locale: String = "de_DE") -> String? { ChargerDetails(watts: watts, fullAt: full).text(locale: Locale(identifier: locale), zone: zone) }
        #expect([text(68, at), text(68, nil), text(nil, at), text(nil, nil)] == ["68 W, full around 18:50", "68 W", "Full around 18:50", nil])
        #expect(text(68, at, "en_US")?.replacing("\u{202F}", with: " ") == "68 W, full around 6:50 PM")
        let charged = PowerReading(battery: BatteryStatus(level: 0.64, isCharging: true), isPluggedIn: true, charger: ChargerDetails(watts: 140, fullAt: at))
        let event = HardwareMonitor.powerEvent(charged, locale: Locale(identifier: "de_DE"), zone: zone)
        #expect(event.leading == "140 W" && event.text == "64%, full 18:50")
    }

    @MainActor @Test func theAlertAddsTheWattsOnceTheyAreKnown() {
        let hud = HUDCenter(), monitor = HardwareMonitor(hud: hud, preferences: Preferences(defaults: nil))
        func power(_ plugged: Bool, charging: Bool = true, watts: Int? = nil) -> PowerReading {
            PowerReading(battery: BatteryStatus(level: 0.64, isCharging: plugged && charging), isPluggedIn: plugged, charger: ChargerDetails(watts: watts))
        }
        monitor.updatePower(power(true, watts: 68))
        #expect(hud.current == nil && monitor.charger?.watts == 68, "Plugged in before jpy started")
        monitor.updatePower(power(false))
        #expect(hud.current?.leading == nil && hud.current?.text == "64%" && monitor.charger == nil && monitor.charging == nil)
        monitor.updatePower(power(true))
        #expect(hud.current?.symbol == "bolt.fill" && hud.current?.leading == nil && monitor.charging?.line == "Charging")
        monitor.updatePower(power(true, watts: 68))
        #expect(hud.current?.leading == "68 W" && monitor.charging?.line == "68 W")
        monitor.updatePower(power(true, charging: false, watts: 68))
        #expect(monitor.charging == nil, "Held at its limit, it does not charge")

        let other = HUDEvent(kind: .volume, symbol: "speaker", tint: .white, level: 1, text: "100")
        hud.show(other)
        monitor.updatePower(power(true, watts: 96))
        #expect(hud.current == other, "Too late, something else shows")
    }

    @Test func identifiesHeadphonesWithoutTreatingBluetoothSpeakersAsHeadphones() {
        #expect(AudioOutput.isHeadphoneOutput(source: 0x6864_706e, model: nil))
        #expect(AudioOutput.isHeadphoneOutput(source: nil, model: "AirPodsPro1,1"))
        #expect(!AudioOutput.isHeadphoneOutput(source: 0x6973_706b, model: nil))
        #expect(!AudioOutput.isHeadphoneOutput(source: nil, model: "Bluetooth Portable Speaker"))
    }

    // MARK: Settings

    @MainActor private func page(_ values: PreferenceValues, asked: @escaping () -> Void = {}) -> HUDSettings {
        let preferences = Preferences(defaults: nil)
        preferences.values = values
        return HUDSettings(monitor: HardwareMonitor(hud: HUDCenter(), preferences: preferences), preferences: preferences, openDevices: {}, ask: asked)
    }

    @Test @MainActor func oneSwitchDoesAllOfIt() {
        var asked = 0
        let page = page(PreferenceValues()) { asked += 1 }
        page.show(true)
        let values = page.preferences.values
        #expect(values.showsLevelsInNotch && values.replacesSystemAlerts && values.hudOptions.volume && values.hudOptions.brightness && asked == 1)
        page.show(false)
        #expect(!page.preferences.values.showsLevels && !page.preferences.values.replacesSystemAlerts && asked == 1)
    }

    @Test @MainActor func theSwitchIsFirstAndTheRestWaitsForIt() throws {
        for isOn in [false, true] {
            var values = PreferenceValues()
            if isOn { values.showsLevelsInNotch = true }
            let items = AccessibilityTree.read(Form { page(values) }.formStyle(.grouped), size: CGSize(width: 540, height: 1100))
            let switches = items.filter { $0.role == "AXCheckBox" || $0.role == "AXSwitch" }
            #expect(switches.first?.label.hasPrefix("Show volume and brightness in the notch") == true, "\(switches.map(\.label))")
            for name in ["Volume", "Display brightness", "Hide the ones macOS shows"] { #expect(try #require(switches.first { $0.label == name }).isEnabled == isOn, "\(name)") }
            #expect(items.contains { $0.label.hasPrefix("Allow ") } == isOn)
            #expect(items.contains { $0.role == "AXButton" && $0.label == "Open Devices" })
        }
    }

    /// Both shown at once, as before the switch for replacing them existed.
    @Test @MainActor func whatSomebodyChoseStays() {
        var values = PreferenceValues()
        (values.hudOptions.showsLevels, values.hudOptions.brightness) = (true, false)
        let page = page(values)
        _ = AccessibilityTree.read(Form { page }.formStyle(.grouped), size: CGSize(width: 540, height: 1100))
        #expect(page.preferences.values == values && values.showsLevelsInNotch && !values.replacesSystemAlerts)
        page.show(false)
        page.show(true)
        #expect(!page.preferences.values.hudOptions.brightness && page.preferences.values.hudOptions.volume)
    }

    @Test func oneAlertDoesNotBringBackTheOthers() {
        var values = PreferenceValues()
        (values.showsHUD, values.hudOptions.lowBattery, values.hudOptions.headphones) = (false, true, true)
        values.showsLevelsInNotch = true
        #expect(values.showsHUD && values.showsLevelsInNotch && !values.showsChargingHUD && !values.hudOptions.lowBattery && !values.hudOptions.headphones)
        // With the others on, they stay.
        values = PreferenceValues()
        values.showsLevelsInNotch = true
        #expect(values.showsChargingHUD)
    }

    @Test func headphonesHaveOneSwitch() {
        var values = PreferenceValues()
        #expect(!values.inUse.contains(.devices) && !values.announcesHeadphones, "Nothing would say it")
        values.announcesHeadphones = true
        #expect(values.announcesHeadphones && values.hudOptions.headphones)
        values.announcesHeadphones = false
        #expect(!values.announcesHeadphones && !values.hudOptions.headphones)

        values = PreferenceValues()
        values.pinned = [.devices]
        #expect(values.announcesHeadphones)
        // Chosen in Alerts before.
        values.hudOptions.headphones = true
        values.announcesHeadphones = false
        #expect(!values.hudOptions.headphones && !values.devicesOptions.announcesHeadphones)
        values.announcesHeadphones = true
        #expect(values.devicesOptions.announcesHeadphones && !values.hudOptions.headphones, "Once, with name and battery")
    }
}
