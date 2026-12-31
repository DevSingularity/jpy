import Foundation
import Testing
@testable import JPYKit

private actor FakeReader: DeviceReading {
    private var reports: [DeviceReport?]
    private(set) var reads = 0
    init(_ reports: DeviceReport?...) { self.reports = reports }
    func set(_ reports: DeviceReport?...) { self.reports = reports }
    /// The last one repeats.
    func read() -> DeviceReport? {
        reads += 1
        return reports.count > 1 ? reports.removeFirst() : reports[0]
    }
}

/// Answers when the test says so. Nothing here talks to Bluetooth.
private actor FakeConnector: DeviceConnecting {
    private(set) var asked: [String] = []
    private var waiting: CheckedContinuation<ConnectOutcome, Never>?
    func connect(_ id: String) async -> ConnectOutcome {
        asked.append(id)
        return await withCheckedContinuation { waiting = $0 }
    }
    func answer(_ outcome: ConnectOutcome) async throws {
        while waiting == nil { try await Task.sleep(for: .milliseconds(5)) }
        waiting?.resume(returning: outcome)
        waiting = nil
    }
}

@MainActor private final class FakeWatcher: DeviceWatching {
    var onChange: (@MainActor () -> Void)?
    nonisolated init() {}
    func start(_ onChange: @escaping @MainActor () -> Void) { self.onChange = onChange }
    func stop() { onChange = nil }
}

private func device(_ name: String, _ level: Int? = nil, _ kind: Device.Kind = .mouse, connected: Bool = true) -> Device {
    Device(id: name, name: name, kind: kind, isConnected: connected, battery: .init(main: level))
}

@MainActor @Suite struct DevicesTests {
    // MARK: Reading

    private static let json = #"""
    {"SPBluetoothDataType":[{"controller_properties":{"controller_state":"attrib_on"},
      "device_connected":[
        {"Maya’s Buds":{"device_address":"A0:00:00:00:00:01","device_minorType":"Headphones","device_batteryLevelLeft":"82%",
          "device_batteryLevelRight":"0%","device_batteryLevelCase":"40%","device_services":"0x1 < HFP AVRCP A2DP >"}},
        {"Desk Mouse":{"device_address":"A0:00:00:00:00:02","device_minorType":"Mouse","device_batteryLevelMain":"7%"}},
        {"Old Keyboard":{"device_address":"A0:00:00:00:00:03","device_minorType":"Keyboard"}},
        {"No Address":{"device_minorType":"Mouse"}}],
      "device_not_connected":[{"Speaker":{"device_address":"A0:00:00:00:00:04","device_minorType":"Speaker","device_batteryLevelMain":"55%"}}]}]}
    """#

    @Test func readsWhatSystemProfilerSays() throws {
        let report = try #require(DeviceProfile.parse(Data(Self.json.utf8)))
        #expect(report.devices.map(\.name) == ["Maya’s Buds", "Desk Mouse", "Old Keyboard", "Speaker"])
        #expect(report.devices.map(\.kind) == [.headphones, .mouse, .keyboard, .speaker])
        #expect(report.devices[0].id == "a00000000001")
        // Zero is a part that did not answer.
        #expect(report.devices[0].battery == BatteryLevels(left: 82, chargingCase: 40))
        #expect(report.devices.map(\.battery.lowest) == [82, 7, nil, nil])
        #expect(report.devices.map(\.isConnected) == [true, true, true, false])
    }

    @Test func tellsOffFromNotAllowed() {
        func state(_ value: String) -> DeviceReport.State? {
            DeviceProfile.parse(Data(#"{"SPBluetoothDataType":[{"controller_properties":{"controller_state":"\#(value)"}}]}"#.utf8))?.state
        }
        #expect(state("attrib_off") == .off && state("attrib_on") == .on && state("attrib_unauthorized") == .unauthorized)
        #expect(DeviceProfile.parse(Data(#"{"SPBluetoothDataType":[]}"#.utf8))?.state == .off)
        #expect(DeviceProfile.parse(Data("nope".utf8)) == nil)
    }

    @Test func percentNeverInventsAValue() {
        #expect(DeviceProfile.percent("87%") == 87 && DeviceProfile.percent(100) == 100)
        #expect([DeviceProfile.percent("0%"), DeviceProfile.percent("140%"), DeviceProfile.percent(""), DeviceProfile.percent(nil)] == [nil, nil, nil, nil])
    }

    @Test func driverLevelsFillOnlyTheGaps() throws {
        let report = try #require(DeviceProfile.parse(Data(Self.json.utf8)))
        let filled = SystemDevices.fill(report, from: ["a00000000002": 50, "a00000000003": 64, "a00000000004": 70])
        #expect(filled.devices.map(\.battery.lowest) == [82, 7, 64, nil])
        #expect(Device.id(fromAddress: "A0-00-00-00-00-03") == "a00000000003" && Device.id(fromAddress: "C02XYZ") == nil)
    }

    @Test func emptyCaseDoesNotHideTheBuds() {
        #expect(BatteryLevels(left: 80, right: 70, chargingCase: 5).lowest == 70)
        #expect(BatteryLevels(chargingCase: 5).lowest == 5)
        #expect(BatteryLevels(main: 50).parts.isEmpty)
        #expect(BatteryLevels(left: 80, chargingCase: 5).parts.map(\.title) == ["Left", "Case"])
    }

    // MARK: Options

    @Test func savedOptionsFromBeforeStillLoad() {
        let values = Preferences.decode(Data(#"{"devicesOptions":{"warnBelow":30,"names":{"a":"Mine"}}}"#.utf8))
        #expect(values.devicesOptions.warnBelow == 30 && values.devicesOptions.names == ["a": "Mine"] && values.devicesOptions.announcesHeadphones)
        #expect(Preferences.decode(Data(#"{"devicesOptions":{}}"#.utf8)).devicesOptions == DevicesOptions())
        var changed = PreferenceValues()
        changed.devicesOptions = DevicesOptions(order: ["b", "a"], hidden: ["c"], names: ["a": "Mine"], warnBelow: 0, announcesHeadphones: false, closedDevice: "a")
        #expect(Preferences.decode(Preferences.encode(changed)) == changed)
    }

    @Test func lowestFirstUntilYouArrangeThem() {
        let devices = [device("Pad"), device("Mouse", 60), device("Keys", 20), device("Away", 5, connected: false)]
        var options = DevicesOptions()
        #expect(options.shown(devices).map(\.id) == ["Keys", "Mouse", "Pad"])
        options.move("Pad", by: -1, in: devices)
        options.move("Keys", by: -1, in: devices)
        #expect(options.shown(devices).map(\.id) == ["Keys", "Pad", "Mouse"])
        #expect(options.shown(devices + [device("New", 1)]).last?.id == "New")
        options.hidden = ["Keys"]
        #expect(options.shown(devices).map(\.id) == ["Pad", "Mouse"])
    }

    @Test func onlyHeadphonesAndSpeakersThatAreAwayCanConnect() {
        let devices = [device("Mouse", connected: false), device("Buds", nil, .headphones, connected: false), device("On", 50, .headphones), device("Box", nil, .speaker, connected: false),
                       device("Phone", nil, .phone, connected: false)]
        var options = DevicesOptions()
        #expect(options.away(devices).map(\.id) == ["Box", "Buds"])
        (options.order, options.hidden) = (["Buds"], ["Box"])
        #expect(options.away(devices).map(\.id) == ["Buds"])
        #expect(BluetoothConnector.address("a00000000001") == "a0-00-00-00-00-01")
    }

    @Test func aNameFromOutsideIsOneShortLine() throws {
        let json = #"{"SPBluetoothDataType":[{"device_not_connected":[{"Buds\n\u202eevil \u0007\#(String(repeating: "x", count: 5000))":{"device_address":"A0:00:00:00:00:01","device_minorType":"Headphones"}}]}]}"#
        let name = try #require(DeviceProfile.parse(Data(json.utf8))?.devices.first?.name)
        #expect(name.count <= 80 && name.hasPrefix("Buds evil") && !name.contains("\n") && !name.unicodeScalars.contains("\u{202e}"))
    }

    @Test func ownNamesComeAndGo() {
        var options = DevicesOptions()
        let mouse = device("Mouse")
        options.rename(mouse, to: "Left hand")
        #expect(options.name(of: mouse) == "Left hand")
        options.rename(mouse, to: " ")
        #expect(options.name(of: mouse) == "Mouse")
        options.rename(mouse, to: "Mouse")
        #expect(options.names.isEmpty)
    }

    @Test func closedNotchFollowsTheOptions() {
        let preferences = Preferences(defaults: nil), model = DevicesModel(preferences: preferences)
        model.loadDemo()
        #expect(model.compact?.text == "34%" && model.compact?.symbol == "computermouse.fill")
        preferences.values.devicesOptions.closedDevice = "a00000000001"
        #expect(model.compact?.text == "76%" && model.compact?.symbol == "earbuds")
        preferences.values.devicesOptions.closedDevice = "a00000000004"
        #expect(model.compact == nil)
        preferences.values.devicesOptions.closedDevice = nil
        preferences.values.devicesOptions.hidden = ["a00000000002"]
        #expect(model.compact?.text == "76%" && model.shown.count == 2)
    }

    // MARK: Alerts

    @Test func onlyNewHeadphonesAreAnnounced() {
        var alerts = DeviceAlerts()
        let options = DevicesOptions(), mouse = device("Mouse", 80), buds = device("Buds", 90, .headphones)
        #expect(alerts.next([mouse, buds], options: options) == nil)
        #expect(alerts.next([], options: options) == nil)
        #expect(alerts.next([mouse, buds], options: options) == DeviceAlert(reason: .connected, name: "Buds", symbol: "headphones", battery: 90))
        #expect(alerts.next([mouse, buds], options: options) == nil)
    }

    @Test func waitsForTheBatteryButNotForever() {
        var alerts = DeviceAlerts()
        let options = DevicesOptions(), silent = device("Buds", nil, .headphones)
        _ = alerts.next([], options: options)
        #expect(alerts.next([silent], options: options, isPatient: true) == nil && alerts.isWaiting)
        #expect(alerts.next([silent], options: options)?.battery == nil && !alerts.isWaiting)

        _ = alerts.next([], options: options)
        _ = alerts.next([silent], options: options, isPatient: true)
        #expect(alerts.next([device("Buds", 55, .headphones)], options: options, isPatient: true)?.battery == 55)

        _ = alerts.next([], options: options)
        _ = alerts.next([silent], options: options, isPatient: true)
        // Left again before it answered.
        #expect(alerts.next([], options: options) == nil && !alerts.isWaiting)
    }

    @Test func warnsOnceUntilCharged() {
        var alerts = DeviceAlerts()
        var options = DevicesOptions()
        func next(_ level: Int) -> DeviceAlert? { alerts.next([device("Mouse", level)], options: options) }
        #expect(next(20) == nil)
        #expect(next(19)?.reason == .low)
        #expect(next(12) == nil && next(21) == nil && next(18) == nil)
        #expect(next(60) == nil && next(15)?.battery == 15)
        options.warnBelow = 0
        #expect(next(60) == nil && next(1) == nil)
        options.warnBelow = 20
        options.hidden = ["Mouse"]
        #expect(next(2) == nil)
    }

    @Test func aWarningNobodyCanSeeIsNotSpent() {
        var alerts = DeviceAlerts()
        let options = DevicesOptions(), mouse = device("Mouse", 15), buds = device("Buds", 15, .headphones)
        #expect(alerts.next([mouse], options: options, isSeen: false) == nil)
        #expect(alerts.next([mouse, buds], options: options, isSeen: false) == nil)
        #expect(alerts.next([mouse, buds], options: options)?.reason == .low, "Hidden by a full screen app or a locked Mac, it waits.")
        #expect(alerts.next([mouse, buds], options: options)?.reason == .low, "The other one, not its arrival from before.")
        #expect(alerts.next([mouse, buds], options: options) == nil)
    }

    @Test func aLastWarningComesAtHalfTheLevel() {
        var alerts = DeviceAlerts()
        let options = DevicesOptions()
        func next(_ level: Int) -> DeviceAlert? { alerts.next([device("Mouse", level)], options: options, timeLeft: { _ in "About 2h left" }) }
        #expect(next(19)?.event.text == "About 2h left" && next(10) == nil)
        #expect(next(9)?.event.leading == "Mouse 9%" && next(5) == nil && next(12) == nil && next(8) == nil)
        #expect(next(70) == nil && next(9) != nil && next(8) == nil, "Below both at once is one warning.")
    }

    @Test func theModelAsksWhetherItCanBeSeen() async throws {
        let (model, watcher) = make(FakeReader(DeviceReport(devices: [device("Mouse", 12)])))
        var warned: [DeviceAlert] = [], isSeen = false
        model.warn = { warned.append($0) }
        model.canBeSeen = { isSeen }
        model.start()
        try await eventually("reads") { model.report != nil }
        #expect(warned.isEmpty)
        isSeen = true
        watcher.onChange?()
        try await eventually("warns once it is seen") { warned.count == 1 }
        model.stop()
    }

    @Test func theClosedNotchCanWaitUntilItMatters() {
        var options = DevicesOptions()
        options.closedOnlyWhenLow = true
        #expect(options.closed([device("Mouse", 60)]) == nil && options.closed([device("Mouse", 60), device("Keys", 19)])?.id == "Keys")
        options.closedDevice = "Mouse"
        #expect(options.closed([device("Mouse", 60), device("Keys", 19)]) == nil)
        options.warnBelow = 0
        #expect(options.closed([device("Mouse", 12)]) == nil && options.closed([device("Mouse", 9)]) != nil)
    }

    @Test func lowHeadphonesSpeakOnce() {
        var alerts = DeviceAlerts()
        let options = DevicesOptions(), buds = device("Buds", 9, .headphones)
        _ = alerts.next([], options: options)
        #expect(alerts.next([buds], options: options)?.reason == .connected)
        #expect(alerts.next([buds], options: options) == nil)
    }

    // MARK: Model

    private func make(_ reader: FakeReader, _ edit: (inout PreferenceValues) -> Void = { _ in }) -> (DevicesModel, FakeWatcher) {
        let preferences = Preferences(defaults: nil), watcher = FakeWatcher()
        edit(&preferences.values)
        return (DevicesModel(preferences: preferences, reader: reader, watcher: watcher, settling: [.zero, .zero, .zero]), watcher)
    }

    private static let away = device("Buds", nil, .headphones, connected: false), there = device("Buds", 70, .headphones)

    private func connectable() -> (DevicesModel, FakeReader, FakeConnector) {
        let reader = FakeReader(DeviceReport(devices: [Self.away])), connector = FakeConnector()
        return (DevicesModel(preferences: Preferences(defaults: nil), reader: reader, watcher: FakeWatcher(), settling: [.zero], connector: connector), reader, connector)
    }

    @Test func connectsWithOnePress() async throws {
        let (model, reader, connector) = connectable()
        model.start()
        model.setVisible(true)
        try await eventually("looks") { model.away == [Self.away] }
        #expect(await connector.asked.isEmpty, "nothing asks for Bluetooth by itself")
        model.press(Self.away)
        try await eventually("connecting") { model.connecting == "Buds" }
        // A second press does not start it again.
        #expect(await model.connect(Self.away) == nil)
        await reader.set(DeviceReport(devices: [Self.there]))
        try await connector.answer(.connected)
        try await eventually("done") { model.connecting == nil }
        #expect(model.shown == [Self.there] && model.away.isEmpty && model.failure == nil)
        #expect(await connector.asked == ["Buds"])
    }

    @Test(arguments: [ConnectOutcome.notReached, .notAllowed]) func saysWhyItDidNotConnect(_ outcome: ConnectOutcome) async throws {
        let (model, _, connector) = connectable()
        var missed: [DevicesModel.ConnectFailure] = []
        model.missed = { missed.append($0) }
        model.start()
        model.setVisible(true)
        model.press(Self.away)
        try await connector.answer(outcome)
        try await eventually("says it") { model.failure != nil }
        #expect(model.failure?.outcome == outcome && outcome.advice?.isEmpty == false && missed.isEmpty)
        #expect(model.escape() && !model.escape() && model.failure == nil)
        // Closed by then, the notch says it instead.
        model.press(Self.away)
        try await eventually("connecting") { model.connecting != nil }
        model.setVisible(false)
        try await connector.answer(outcome)
        try await eventually("missed") { missed.count == 1 }
        #expect(model.failure == nil)
    }

    @Test func searchFindsAwayOnesWithoutTheComponent() async {
        let (model, _, connector) = connectable()
        model.preferences.values.devicesOptions.names = ["Buds": "Running"]
        #expect(await model.lookForAway().map(\.name) == ["Running"])
        #expect(await connector.asked.isEmpty && !model.isWorking)
    }

    @Test func theDemoConnectsNothing() async {
        let connector = FakeConnector(), model = DevicesModel(preferences: Preferences(defaults: nil), reader: FakeReader(nil), watcher: FakeWatcher(), connector: connector)
        model.loadDemo()
        #expect(model.away.map(\.name) == ["Kitchen speaker"])
        #expect(await model.connect(model.away[0]) == nil)
        #expect(await connector.asked.isEmpty)
    }

    @Test func announcesAnArrivalWithItsBattery() async throws {
        let reader = FakeReader(DeviceReport())
        let (model, watcher) = make(reader)
        var heard: [DeviceAlert] = []
        model.warn = { heard.append($0) }
        model.start()
        try await eventually("looks once") { model.report != nil }
        await reader.set(DeviceReport(devices: [device("Buds", nil, .headphones)]), DeviceReport(devices: [device("Buds", 70, .headphones)]))
        watcher.onChange?()
        try await eventually("announces") { !heard.isEmpty }
        #expect(heard.map(\.battery) == [70])
        model.stop()
        #expect(watcher.onChange == nil)
    }

    @Test func restsWhenNothingAsksForIt() async throws {
        let reader = FakeReader(DeviceReport(devices: [device("Mouse", 50)]))
        let (model, watcher) = make(reader) {
            $0.devicesOptions.warnBelow = 0
            $0.devicesOptions.announcesHeadphones = false
        }
        model.start()
        #expect(watcher.onChange == nil && !model.isWorking)
        model.preferences.values.compactOrder = [.devices]
        try await eventually("looks for the closed notch") { model.compact?.text == "50%" }
        #expect(model.isWorking)
        model.preferences.values.compactOrder = []
        try await eventually("rests") { !model.isWorking }
        #expect(watcher.onChange == nil)

        model.setVisible(true)
        #expect(model.isWorking)
        model.setVisible(false)
        #expect(!model.isWorking)
        // Reopening soon after shows what is known already.
        #expect(await reader.reads == 1)
        model.stop()
    }

    @Test func opensWithAFreshLookAfterBluetoothWasOff() async throws {
        let reader = FakeReader(DeviceReport(state: .off), DeviceReport(devices: [device("Mouse", 50)]))
        let (model, _) = make(reader)
        model.setVisible(true)
        try await eventually("sees it is off") { model.report?.state == .off }
        model.setVisible(false)
        model.setVisible(true)
        try await eventually("sees the mouse") { model.shown.count == 1 }
        model.setVisible(false)
    }

    @Test func failureIsShownAndKeepsWhatWasKnown() async throws {
        let reader = FakeReader(nil)
        let (model, _) = make(reader)
        model.setVisible(true)
        try await eventually("fails") { model.hasFailed }
        #expect(model.report == nil)
        await reader.set(DeviceReport(devices: [device("Mouse", 50)]))
        model.retry()
        try await eventually("recovers") { model.shown.count == 1 && !model.hasFailed }
        await reader.set(nil)
        model.retry()
        try await eventually("fails again") { model.hasFailed }
        #expect(model.shown.count == 1)
        model.setVisible(false)
    }

    @Test func tellsHowLongItLasts() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var use = BatteryUse(level: 60, at: start), now = start
        func pass(_ minutes: Double, _ level: Int) { now += minutes * 60; use.see(level, at: now) }
        pass(15, 60)
        pass(15, 50)
        #expect(use.left == nil)
        for _ in 0..<7 { pass(15, 50) }
        #expect(use.text == nil)
        pass(15, 40)
        // Ten percent took two hours.
        #expect(use.left == 28_800.0 && use.text == "About 8h of use left")
        // A night asleep is no use.
        pass(600, 40)
        #expect(use.left == 28_800.0)
        for _ in 0..<4 { pass(15, 40) }
        #expect(use.left == 25_200.0)
        // Charged, so it starts over.
        pass(5, 90)
        #expect(use.left == nil)
        pass(-60, 80)
        #expect(use.left == nil && use.level == 80)
    }

    @Test func useSurvivesARestartAndForgetsWhatIsGone() throws {
        let defaults = MemoryDefaults()
        func make() -> DevicesModel { DevicesModel(preferences: Preferences(defaults: nil), reader: FakeReader(nil), watcher: FakeWatcher(), defaults: defaults) }
        let first = make(), start = Date(timeIntervalSinceReferenceDate: 0)
        for step in 0...20 { first.follow([device("Mouse", 90 - step), device("Away", nil, connected: false)], at: start + Double(step) * 600) }
        #expect(first.timeLeft(device("Mouse", 70)) == "About 12h of use left")
        #expect(first.timeLeft(device("Mouse", 65)) == nil)
        let later = make()
        #expect(later.use == first.use && later.use.count == 1)
        later.follow([], at: start + 13_000)
        #expect(later.use.isEmpty && make().use.isEmpty)
    }

    @Test func demoAsksNothing() async {
        let reader = FakeReader(DeviceReport())
        let (model, watcher) = make(reader)
        model.loadDemo()
        model.start()
        model.setVisible(true)
        model.retry()
        #expect(!model.isWorking && watcher.onChange == nil)
        #expect(await reader.reads == 0)
        #expect(model.shown.compactMap(model.timeLeft) == ["About 10h of use left"], "From the sample, not from this Mac")
    }
}
