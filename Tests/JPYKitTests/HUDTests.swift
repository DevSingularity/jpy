import Foundation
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
}
