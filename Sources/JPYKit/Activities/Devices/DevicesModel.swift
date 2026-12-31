import Foundation
import Observation

@MainActor @Observable
final class DevicesModel: ActivityModel {
    let preferences: Preferences
    /// nil until the first look.
    private(set) var report: DeviceReport?
    private(set) var hasFailed = false

    /// Set while one is being connected, by address.
    private(set) var connecting: String?
    /// What did not connect, until somebody read it.
    private(set) var failure: ConnectFailure?

    /// The same, when nobody looks at Devices any more.
    @ObservationIgnored var missed: (ConnectFailure) -> Void = { _ in }
    /// Headphones that connected, or a battery running low.
    @ObservationIgnored var warn: (DeviceAlert) -> Void = { _ in }
    /// False while the Mac is locked or another app covers the notch.
    @ObservationIgnored var canBeSeen: () -> Bool = { true }

    /// By address.
    private(set) var use: [String: BatteryUse] = [:]
    @ObservationIgnored private let defaults: UserDefaults?
    static let useKey = "devices.use"

    @ObservationIgnored private let reader: any DeviceReading
    @ObservationIgnored private let watcher: any DeviceWatching
    @ObservationIgnored private let connector: any DeviceConnecting
    /// How long a new device gets to settle, then to tell its battery.
    @ObservationIgnored private let settling: [Duration]
    @ObservationIgnored private var alerts = DeviceAlerts()
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var plan: Plan?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var arrival: Task<Void, Never>?
    @ObservationIgnored private var choices: ChoiceWatch<Choices>?

    struct ConnectFailure: Equatable {
        var device: Device
        var outcome: ConnectOutcome
    }

    private struct Choices: Equatable {
        var showsClosed: Bool
        var isSeen: Bool
        var options: DevicesOptions
    }

    /// Why jpy looks at devices now, which sets how often. Connecting and disconnecting always counts.
    enum Plan: Equatable {
        case visible, closed, warnings, arrivals

        var interval: TimeInterval? {
            switch self {
            case .visible: 120
            case .closed: 300
            case .warnings: 900
            case .arrivals: nil
            }
        }
    }

    convenience init(preferences: Preferences? = nil) {
        self.init(preferences: preferences ?? Preferences(defaults: nil), reader: SystemDevices(), watcher: SystemDeviceWatcher(), defaults: .standard)
    }

    init(preferences: Preferences, reader: any DeviceReading, watcher: any DeviceWatching, settling: [Duration] = [.seconds(1.5), .seconds(3), .seconds(5)],
         connector: any DeviceConnecting = BluetoothConnector(), defaults: UserDefaults? = nil) {
        self.preferences = preferences
        self.reader = reader
        self.watcher = watcher
        self.connector = connector
        self.settling = settling
        self.defaults = defaults
        use = defaults?.data(forKey: Self.useKey).flatMap { try? JSONDecoder().decode([String: BatteryUse].self, from: $0) } ?? [:]
    }

    var options: DevicesOptions { preferences.values.devicesOptions }
    var devices: [Device] { report?.devices ?? [] }
    var shown: [Device] { options.shown(devices) }
    var away: [Device] { options.away(devices) }
    /// Everything paired, for settings.
    var paired: [Device] { options.sorted(devices) }

    var compact: CompactItem? {
        guard let device = options.closed(devices), let level = device.battery.lowest else { return nil }
        return CompactItem(activity: .devices, symbol: device.symbol, tint: BatteryTint.color(level, warnBelow: options.warnBelow), text: "\(level)%")
    }

    func start() {
        guard !isRunning, !isDemo else { return }
        isRunning = true
        choices = ChoiceWatch { [preferences] in
            Choices(showsClosed: preferences.values.showsWhileClosed(.devices), isSeen: preferences.isNotchSeen, options: preferences.values.devicesOptions)
        } onChange: { [weak self] _ in self?.follow() }
    }

    func stop() {
        isRunning = false
        choices = nil
        setVisible(false)
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        isVisible = visible
        if !visible { failure = nil }
        // Turning Bluetooth on sends no notice, so opening the panel looks again.
        if visible, report?.state != .on { lastRead = nil }
        follow()
    }

    func retry() {
        guard !isDemo else { return }
        Task { await look() }
    }

    func escape() -> Bool {
        guard failure != nil else { return false }
        failure = nil
        return true
    }

    // MARK: Connecting

    /// For the tile, which says why it did not work.
    func press(_ device: Device) {
        Task {
            guard let outcome = await connect(device), outcome != .connected else { return }
            let failure = ConnectFailure(device: device, outcome: outcome)
            if isVisible { self.failure = failure } else { missed(failure) }
        }
    }

    /// nil while another one is being connected.
    func connect(_ device: Device) async -> ConnectOutcome? {
        guard !isDemo, connecting == nil else { return nil }
        (connecting, failure) = (device.id, nil)
        defer { connecting = nil }
        let outcome = await connector.connect(device.id)
        // Its row then changes at once instead of offering Connect again.
        if outcome == .connected, plan != nil { await look() }
        return outcome
    }

    /// A look of its own for Search, because Devices may not be in the notch. With your own names.
    func lookForAway() async -> [Device] {
        let options = options
        return options.away(await reader.read()?.devices ?? []).map { device in
            var named = device
            named.name = options.name(of: device)
            return named
        }
    }

    // MARK: Looking

    var isWorking: Bool { plan != nil }

    private var wantedPlan: Plan? {
        if isVisible { return .visible }
        guard isRunning else { return nil }
        let shows = preferences.values.showsWhileClosed(.devices), warns = options.warnBelow > 0
        guard preferences.isNotchSeen else { return shows || warns || options.announcesHeadphones ? .arrivals : nil }
        if shows { return .closed }
        if warns { return .warnings }
        return options.announcesHeadphones ? .arrivals : nil
    }

    private func follow() {
        let wanted = wantedPlan
        guard wanted != plan else { return }
        if plan == nil {
            // Whatever connected while nobody looked is not news.
            alerts = DeviceAlerts()
            watcher.start { [weak self] in self?.somethingChanged() }
        }
        plan = wanted
        polling?.cancel()
        polling = nil
        guard let wanted else {
            arrival?.cancel()
            return watcher.stop()
        }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.timeToNextLook(wanted) else { return }
                if wait > 0 { try? await Task.sleep(for: .seconds(wait), tolerance: .seconds(wait / 10)) }
                guard !Task.isCancelled else { return }
                await self?.look()
            }
        }
    }

    /// nil when only a new device is worth another look.
    private func timeToNextLook(_ plan: Plan) -> TimeInterval? {
        guard let lastRead else { return 0 }
        guard let interval = plan.interval else { return nil }
        return max(0, interval - max(0, Date().timeIntervalSince(lastRead)))
    }

    /// Looks again until a new device told its battery, but not forever.
    private func somethingChanged() {
        arrival?.cancel()
        arrival = Task { [weak self, settling] in
            for (index, wait) in settling.enumerated() {
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled else { return }
                await self?.look(isPatient: index < settling.count - 1)
                guard self?.alerts.isWaiting == true else { return }
            }
        }
    }

    private func look(isPatient: Bool = true) async {
        lastRead = Date()
        let report = await reader.read()
        guard plan != nil else { return }
        hasFailed = report == nil
        guard let report else { return }
        self.report = report
        if report.state == .on { follow(report.devices, at: Date()) }
        if let alert = alerts.next(report.devices, options: options, isPatient: isPatient, isSeen: canBeSeen(), timeLeft: { use[$0.id]?.brief }) { warn(alert) }

    }

    /// Split out so tests can choose the time.
    func follow(_ devices: [Device], at date: Date) {
        // Forgets what is no longer paired.
        var next = use.filter { id, _ in devices.contains { $0.id == id } }
        for device in devices where device.isConnected {
            guard let level = device.battery.lowest else { continue }
            if next[device.id] == nil { next[device.id] = BatteryUse(level: level, at: date) } else { next[device.id]?.see(level, at: date) }
        }
        guard next != use else { return }
        use = next
        if let data = try? JSONEncoder().encode(next) { defaults?.set(data, forKey: Self.useKey) }
    }

    /// "About 5h of use left", once that is known.
    func timeLeft(_ device: Device) -> String? {
        guard device.battery.lowest == use[device.id]?.level else { return nil }
        return use[device.id]?.text
    }

    // MARK: Demo

    enum DemoState { case away, connecting, failed, none }

    func showDemo(_ state: DemoState) {
        if state == .none { report = DeviceReport(devices: []) }
        guard let speaker = devices.first(where: \.canConnect) else { return }
        if state == .away { report = DeviceReport(devices: devices.map { Device(id: $0.id, name: $0.name, kind: $0.kind, isConnected: false) }) }
        connecting = state == .connecting ? speaker.id : nil
        failure = state == .failed ? ConnectFailure(device: speaker, outcome: .notReached) : nil
    }

    func loadDemo() {
        isDemo = true
        report = DeviceReport(devices: [
            Device(id: "a00000000001", name: "Maya's earbuds", kind: .headphones, battery: .init(left: 82, right: 76, chargingCase: 40)),
            Device(id: "a00000000002", name: "Desk mouse", kind: .mouse, battery: .init(main: 34)),
            Device(id: "a00000000003", name: "Keyboard", kind: .keyboard, battery: .init(main: 91)),
            Device(id: "a00000000004", name: "Kitchen speaker", kind: .speaker, isConnected: false),
        ])
        // Lost a percent every 18 minutes, so its 34 last about 10 hours.
        let start = Date(timeIntervalSince1970: 0)
        var mouse = BatteryUse(level: 41, at: start)
        for drop in 0...6 { mouse.see(40 - drop, at: start + Double(drop) * 18 * 60) }
        use = ["a00000000002": mouse]
    }
}
