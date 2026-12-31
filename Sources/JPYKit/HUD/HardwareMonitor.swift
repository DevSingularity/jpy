import AppKit
import Observation
import SwiftUI

/// Watches volume, brightness and power, and reports changes to the HUD.
@MainActor @Observable
final class HardwareMonitor {
    private(set) var battery: BatteryStatus?
    /// Set only while the battery is charging.
    private(set) var charger: ChargerDetails?
    /// This Mac's row in Devices.
    var charging: MacCharging? { battery.flatMap { battery in charger.map { MacCharging(level: battery.level, details: $0) } } }
    private(set) var access = AppAccess.Reach.nothing
    private(set) var hasAsked = false
    /// The keys belong to no app, so some apps are not enough.
    var accessibilityGranted: Bool { access == .everyApp }
    private(set) var mediaKeyTapAvailable = false
    private(set) var isRunning = false
    private let hud: HUDCenter
    private let preferences: Preferences

    /// Set by the notch. The keys go to macOS and its own display when nothing here could show what they did.
    @ObservationIgnored var canBeSeen: () -> Bool = { true }
    @ObservationIgnored private var demo = false
    @ObservationIgnored private var output: AudioOutput?
    @ObservationIgnored private var audioState: AudioState?
    @ObservationIgnored private var routeListener: AudioListener?
    @ObservationIgnored private var outputListeners: [AudioListener] = []
    @ObservationIgnored private var headphoneListener: AudioListener?
    @ObservationIgnored private var headphoneState: Bool?
    @ObservationIgnored private var watchesVolume = false
    @ObservationIgnored private var display: DisplayBrightness?
    @ObservationIgnored private var displayObserver: NSObjectProtocol?
    @ObservationIgnored private var displaySetup: Task<Void, Never>?
    @ObservationIgnored private var audioSetup: Task<Void, Never>?
    @ObservationIgnored private var brightness: Double?
    @ObservationIgnored private var keyboardLight: KeyboardLight?
    @ObservationIgnored private var watchesKeyboardLight = false
    @ObservationIgnored private var powerSource: PowerSourceWatch?
    @ObservationIgnored private var powerRead: Task<Void, Never>?
    @ObservationIgnored private var previousPower: PowerReading?
    /// The alert about the charger that shows now.
    @ObservationIgnored private var saidPower: HUDEvent?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var accessObserver: NSObjectProtocol?
    @ObservationIgnored private var mediaTap: MediaKeyTap?
    @ObservationIgnored private var trustCheck: Task<Void, Never>?
    @ObservationIgnored private var wantedReplacement = false

    init(hud: HUDCenter, preferences: Preferences) {
        self.hud = hud
        self.preferences = preferences
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        if let accessObserver { DistributedNotificationCenter.default().removeObserver(accessObserver) }
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
    }

    func start() {
        guard !isRunning, !demo else { return }
        isRunning = true
        Task { [weak self] in
            let changed: @MainActor () -> Void = { [weak self] in self?.readPower() }
            let initial = await Task.detached(priority: .utility) {
                (PowerSourceWatch(changed: changed), PowerReading.read())
            }.value
            guard let self else { return }
            self.powerSource = initial.0
            initial.0?.start()
            self.updatePower(initial.1)
        }
        observe(NSApplication.didChangeScreenParametersNotification) { [weak self] in self?.updateDisplay() }
        observe(NSApplication.didBecomeActiveNotification) { [weak self] in self?.checkAccessibility() }
        // Sent when the Accessibility list changes, a moment before the new answer is ready.
        accessObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self?.checkAccessibility()
            }
        }
        syncPreferences()
        trackPreferences()
    }

    private func readPower() {
        powerRead?.cancel()
        powerRead = Task { [weak self] in
            let reading = await Task.detached(priority: .utility) { PowerReading.read() }.value
            guard !Task.isCancelled else { return }
            self?.updatePower(reading)
        }
    }

    private func setDisplayMonitoring(_ enabled: Bool) {
        if enabled {
            guard display == nil, displaySetup == nil else { return }
            displaySetup = Task { [weak self] in
                let display = await Task.detached(priority: .utility) { DisplayBrightness() }.value
                guard !Task.isCancelled, let self, let display else { return }
                self.display = display
                self.displayObserver = display.observe { [weak self] in self?.brightnessChanged() }
                self.updateDisplay()
            }
        } else {
            displaySetup?.cancel()
            displaySetup = nil
            if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
            displayObserver = nil
            display = nil
            brightness = nil
        }
    }

    private func setAudioMonitoring(_ enabled: Bool) {
        if enabled {
            guard routeListener == nil, audioSetup == nil else { return }
            audioSetup = Task { [weak self] in
                let changed: @MainActor () -> Void = { [weak self] in self?.switchOutput() }
                let initial = await Task.detached(priority: .utility) {
                    (AudioOutput.observeDefault(change: changed), AudioOutput.defaultDevice.map(AudioOutput.init))
                }.value
                guard !Task.isCancelled, let self else { return }
                self.routeListener = initial.0
                if self.output == nil {
                    self.setOutput(initial.1)
                    self.headphoneState = self.showsHeadphones ? self.output?.usesHeadphones : nil
                }
            }
        } else {
            audioSetup?.cancel()
            audioSetup = nil
            routeListener = nil
            setOutput(nil)
        }
    }

    func checkAccessibility() {
        guard isRunning else { return }
        guard trustCheck == nil else { return }
        trustCheck = Task { [weak self] in
            let access = await Task.detached(priority: .utility) { AppAccess.system.reach }.value
            guard let self else { return }
            self.trustCheck = nil
            if self.access != access { self.access = access }
            self.updateTap()
        }
    }

    func requestAccessibility() {
        guard isRunning else { return }
        hasAsked = true
        AppAccess.system.request()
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
                self?.syncPreferences()
                self?.trackPreferences()
            }
        }
    }

    private func syncPreferences() {
        let values = preferences.values
        if values.replacesSystemAlerts && !wantedReplacement { checkAccessibility() }
        wantedReplacement = values.replacesSystemAlerts
        syncAlerts()
        setAudioMonitoring(watchesVolume || showsHeadphones)
        setDisplayMonitoring(values.showsLevels && values.hudOptions.brightness)
        updateTap()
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

    func takes(_ key: MediaKey.Key) -> Bool {
        let options = preferences.values.hudOptions
        return [.brightnessUp, .brightnessDown].contains(key) ? options.brightness && canBeSeen() : options.volume && canBeSeen()
    }

    private func handle(_ key: MediaKey.Key, fine: Bool, pointer: CGPoint) -> Bool {
        guard takes(key) else { return false }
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
        setOutput(device.map(AudioOutput.init))
        if showsHeadphones { headphonesChanged() }
    }

    private func setOutput(_ output: AudioOutput?) {
        outputListeners = []
        headphoneListener = nil
        self.output = output
        audioState = output?.state
        if watchesVolume { listenToVolume() }
        if showsHeadphones { listenToHeadphones() }
    }

    private var showsHeadphones: Bool {
        preferences.values.showsHUD && preferences.values.hudOptions.headphones
    }

    private func syncAlerts() {
        let values = preferences.values
        let volume = values.showsLevels && values.hudOptions.volume
        if volume != watchesVolume {
            watchesVolume = volume
            audioState = output?.state
            if volume { listenToVolume() } else { outputListeners = [] }
        }
        if showsHeadphones {
            if headphoneState == nil {
                headphoneState = output?.usesHeadphones
                listenToHeadphones()
            }
        } else {
            headphoneListener = nil
            headphoneState = nil
        }
        let keyboard = values.showsHUD && values.hudOptions.keyboardLight
        if keyboard != watchesKeyboardLight {
            watchesKeyboardLight = keyboard
            keyboardLight = keyboard ? KeyboardLight { [weak self] level in
                guard let self, self.preferences.values.hudOptions.keyboardLight else { return }
                self.show(Self.keyboardEvent(level))
            } : nil
        }
    }

    private func listenToVolume() {
        outputListeners = output?.observe { [weak self] in self?.audioChanged() } ?? []
    }

    private func listenToHeadphones() {
        headphoneListener = output?.observeHeadphoneSource { [weak self] in self?.headphonesChanged() }
    }

    private func headphonesChanged() {
        guard showsHeadphones else { return }
        let next = output?.usesHeadphones == true
        defer { headphoneState = next }
        guard let before = headphoneState, before != next else { return }
        show(Self.headphoneEvent(connected: next))
    }

    private func audioChanged() {
        guard let output else { return }
        guard AudioOutput.defaultDevice == output.device else {
            switchOutput()
            return
        }
        let state = output.state
        defer { audioState = state }
        guard preferences.values.showsLevels, preferences.values.hudOptions.volume,
              let previous = audioState, let state, previous != state else { return }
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
        guard preferences.values.showsLevels, preferences.values.hudOptions.brightness, let previous = brightness, let level,
              DisplayBrightness.isClearStep(from: previous, to: level) else { return }
        show(Self.brightnessEvent(level))
    }

    func updatePower(_ reading: PowerReading?) {
        let previous = previousPower
        previousPower = reading
        if battery != reading?.battery { battery = reading?.battery }
        let charger = reading.flatMap { $0.battery.isCharging ? $0.charger : nil }
        if self.charger != charger { self.charger = charger }

        guard let reading, let previous else { return }
        let options = preferences.values.hudOptions
        if options.lowBattery && reading.justReachedLowBattery(from: previous, threshold: options.threshold) {
            show(Self.lowBatteryEvent(reading.battery.level))
        } else if previous.isPluggedIn != reading.isPluggedIn && preferences.values.showsChargingHUD {
            sayPower(reading)
        } else if reading.isPluggedIn, reading.charger != previous.charger, let saidPower, hud.current == saidPower {
            // The charger tells its watts a moment after it is plugged in.
            sayPower(reading)
        }
    }

    private func sayPower(_ reading: PowerReading) {
        show(Self.powerEvent(reading))
        saidPower = hud.current
    }

    private func show(_ event: HUDEvent) {
        let values = preferences.values
        guard values.showsHUD else { return }
        hud.show(values.hudOptions.style.apply(to: event), for: values.hudOptions.duration.seconds)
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

    private static func keyboardEvent(_ level: Double) -> HUDEvent {
        HUDEvent(kind: .limit, symbol: "light.max", tint: Theme.yellow, level: level,
                 text: String(Int((level * 100).rounded())))
    }

    private static func headphoneEvent(connected: Bool) -> HUDEvent {
        HUDEvent(kind: .limit, symbol: "headphones", tint: Theme.primary, level: nil,
                 text: connected ? "Connected" : "Disconnected")
    }

    private static func lowBatteryEvent(_ level: Double) -> HUDEvent {
        HUDEvent(kind: .power, symbol: "battery.25percent", tint: Theme.red, level: nil,
                 text: "\(Int((level * 100).rounded()))%")
    }

    static func powerEvent(_ reading: PowerReading, locale: Locale = .current, zone: TimeZone = .current) -> HUDEvent {
        let level = reading.battery.level, pluggedIn = reading.isPluggedIn
        let iconLevel = Int((level * 4).rounded()) * 25
        let full = pluggedIn ? reading.charger.fullText(isShort: true, locale: locale, zone: zone) : nil
        return HUDEvent(kind: .power, symbol: pluggedIn ? "bolt.fill" : "battery.\(iconLevel)percent",
                        tint: pluggedIn ? Theme.green : Theme.primary, level: nil,
                        text: ["\(Int((level * 100).rounded()))%", full].compactMap { $0 }.joined(separator: ", "),
                        leading: pluggedIn ? reading.charger.watts.map { "\($0) W" } : nil)
    }

    func loadDemo() {
        demo = true
        battery = BatteryStatus(level: 0.8, isCharging: false)
    }

    func showDemo(_ charger: ChargerDetails, level: Double = 0.64) {
        (battery, self.charger) = (BatteryStatus(level: level, isCharging: true), charger)
    }

    static let demoEvents: [(String, HUDEvent)] = [
        ("volume", volumeEvent(AudioState(level: 1, isMuted: false))),
        ("brightness", brightnessEvent(0.63)),
        ("keyboard-light", keyboardEvent(0.38)),
        ("power", powerEvent(PowerReading(battery: BatteryStatus(level: 0.82, isCharging: true), isPluggedIn: true, charger: ChargerDetails(watts: 70)))),
        ("headphones", headphoneEvent(connected: true)),
        ("low-battery", lowBatteryEvent(0.2)),
    ]
}
