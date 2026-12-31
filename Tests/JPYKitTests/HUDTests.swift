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
            for name in ["Volume", "Display brightness", "Replace system alerts"] { #expect(try #require(switches.first { $0.label == name }).isEnabled == isOn, "\(name)") }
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
