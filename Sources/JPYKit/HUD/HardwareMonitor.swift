import AppKit
import IOKit.ps
import Observation
import SwiftUI

/// Watches volume, brightness and power, and reports changes to the HUD.
@MainActor @Observable
final class HardwareMonitor {
    private(set) var battery: BatteryStatus?
    private(set) var accessibilityGranted = false
    private(set) var mediaKeyTapAvailable = false
    private(set) var isRunning = false
    private let hud: HUDCenter
    private let preferences: Preferences

    @ObservationIgnored private var demo = false
    @ObservationIgnored private var output: AudioOutput?
    @ObservationIgnored private var audioState: AudioState?
    @ObservationIgnored private var routeListener: AudioListener?
    @ObservationIgnored private var outputListeners: [AudioListener] = []
    @ObservationIgnored private var display: DisplayBrightness?
    @ObservationIgnored private var brightness: Double?
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var pluggedIn: Bool?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var mediaTap: MediaKeyTap?

    init(hud: HUDCenter, preferences: Preferences) {
        self.hud = hud
        self.preferences = preferences
    }

    deinit {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func start() {
        guard !isRunning, !demo else { return }
        isRunning = true
        routeListener = AudioOutput.observeDefault { [weak self] in self?.switchOutput() }
        switchOutput()

        if let display = DisplayBrightness() {
            self.display = display
            observers.append(display.observe { [weak self] in self?.brightnessChanged() })
            updateDisplay()
            observe(NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.updateDisplay() }
        }

        updatePower()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            MainActor.assumeIsolated {
                Unmanaged<HardwareMonitor>.fromOpaque(context).takeUnretainedValue().updatePower()
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }

        checkAccessibility()
        observe(NSApplication.didBecomeActiveNotification) { [weak self] in self?.checkAccessibility() }
        trackPreferences()
    }

    func checkAccessibility() {
        guard isRunning else { return }
        let granted = AXIsProcessTrusted()
        if accessibilityGranted != granted { accessibilityGranted = granted }
        updateTap()
    }

    func requestAccessibility() {
        guard isRunning else { return }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        checkAccessibility()
    }

    private func observe(_ name: Notification.Name, action: @escaping @MainActor () -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        })
    }

    private var shouldInterceptKeys: Bool {
        preferences.values.replacesSystemAlerts && accessibilityGranted
    }

    private func trackPreferences() {
        withObservationTracking { _ = preferences.values } onChange: { [weak self] in
            Task { @MainActor in
                self?.checkAccessibility()
                self?.trackPreferences()
            }
        }
    }

    private func updateTap() {
        if shouldInterceptKeys {
            if mediaTap == nil {
                mediaTap = MediaKeyTap { [weak self] in
                    self?.shouldInterceptKeys == true
                } handle: { [weak self] key, fine, pointer in
                    self?.handle(key, fine: fine, pointer: pointer) == true
                }
            }
        } else {
            mediaTap = nil
        }
        let available = mediaTap != nil
        if mediaKeyTapAvailable != available { mediaKeyTapAvailable = available }
    }

    private func handle(_ key: MediaKey.Key, fine: Bool, pointer: CGPoint) -> Bool {
        switch key {
        case .volumeUp, .volumeDown, .mute:
            switchOutput()
            guard let output, output.apply(key, fine: fine) else { return false }
            if let state = output.state {
                audioState = state
                show(Self.volumeEvent(state))
            }
        case .brightnessUp, .brightnessDown:
            guard let display, let level = display.step(up: key == .brightnessUp, fine: fine, pointer: pointer) else { return false }
            brightness = level
            show(Self.brightnessEvent(level))
        }
        return true
    }

    private func switchOutput() {
        let device = AudioOutput.defaultDevice
        guard device != output?.device else { return }
        outputListeners = []
        output = device.map(AudioOutput.init)
        audioState = output?.state
        outputListeners = output?.observe { [weak self] in self?.audioChanged() } ?? []
    }

    private func audioChanged() {
        guard let output else { return }
        guard AudioOutput.defaultDevice == output.device else {
            switchOutput()
            return
        }
        let state = output.state
        defer { audioState = state }
        guard let previous = audioState, let state, previous != state else { return }
        if previous.isMuted != state.isMuted || abs(previous.level - state.level) >= 0.001 {
            show(Self.volumeEvent(state))
        }
    }

    private func updateDisplay() {
        display?.updateDisplay()
        brightness = display?.level
    }

    private func brightnessChanged() {
        let level = display?.level
        defer { brightness = level }
        guard let previous = brightness, let level, DisplayBrightness.isClearStep(from: previous, to: level) else { return }
        show(Self.brightnessEvent(level))
    }

    private func updatePower() {
        let reading = PowerReading.read()
        let previous = pluggedIn
        pluggedIn = reading?.isPluggedIn
        if battery != reading?.battery { battery = reading?.battery }

        guard let reading, let previous, previous != reading.isPluggedIn, preferences.values.showsChargingHUD else { return }
        show(Self.powerEvent(level: reading.battery.level, pluggedIn: reading.isPluggedIn))
    }

    private func show(_ event: HUDEvent) {
        let shows = event.kind == .power ? preferences.values.showsHUD : preferences.values.showsLevels
        if shows { hud.show(event) }
    }

    private static func volumeEvent(_ state: AudioState) -> HUDEvent {
        let level = state.isMuted ? 0 : state.level
        return HUDEvent(kind: .volume, symbol: state.symbol, tint: Theme.primary, level: level,
                        text: String(Int((level * 100).rounded())))
    }

    private static func brightnessEvent(_ level: Double) -> HUDEvent {
        HUDEvent(kind: .brightness, symbol: "sun.max.fill", tint: Theme.yellow, level: level,
                 text: String(Int((level * 100).rounded())))
    }

    private static func powerEvent(level: Double, pluggedIn: Bool) -> HUDEvent {
        let iconLevel = Int((level * 4).rounded()) * 25
        return HUDEvent(kind: .power, symbol: pluggedIn ? "bolt.fill" : "battery.\(iconLevel)percent",
                        tint: pluggedIn ? Theme.green : Theme.primary, level: nil,
                        text: "\(Int((level * 100).rounded()))%")
    }

    func loadDemo() {
        demo = true
        battery = BatteryStatus(level: 0.8, isCharging: false)
    }

    static let demoEvents: [(String, HUDEvent)] = [
        ("volume", volumeEvent(AudioState(level: 1, isMuted: false))),
        ("brightness", brightnessEvent(0.63)),
        ("power", powerEvent(level: 0.82, pluggedIn: true)),
    ]
}
