import AppKit
import Darwin
import SwiftUI
import Testing
@testable import JPYKit

@Suite struct SystemTests {
    @Test func cpuUsesDeltasAndCountsNiceAsUser() throws {
        let baseline = CPUTicks(user: 100, nice: 80, system: 50, idle: 470)
        let next = CPUTicks(user: 115, nice: 85, system: 60, idle: 540)
        let reading = try #require(CPUTicks.load(current: [next], previous: [baseline]))
        #expect(abs(reading.user - 0.2) < 0.001)
        #expect(abs(reading.system - 0.1) < 0.001)
        #expect(abs(reading.total - 0.3) < 0.001)
        #expect(abs(reading.idle - 0.7) < 0.001)
        #expect(CPUTicks.load(current: [baseline], previous: [next]) == nil)
        #expect(CPUTicks.load(current: [next, next], previous: [baseline]) == nil)
    }

    @Test func byteRatesSkipResetsNewDevicesAndExitedDevices() {
        let large = UInt64(UInt32.max) * 5
        let baseline = [
            "stable": SystemBytes(input: large, output: large),
            "reset": SystemBytes(input: large, output: large),
            "gone": SystemBytes(input: large, output: large)
        ]
        let current = [
            "stable": SystemBytes(input: large + 6_000, output: large + 3_000),
            "reset": SystemBytes(input: 1, output: 1),
            "new": SystemBytes(input: large, output: large)
        ]
        #expect(SystemBytes.combinedRate(current: current, previous: baseline, seconds: 2)
                == SystemRate(input: 3_000, output: 1_500))
        #expect(SystemBytes(input: 1, output: 100).rate(since: .init(input: 10, output: 10), seconds: 2) == nil)
    }

    @Test func sleepingAndDelayedIntervalsNeedANewBaseline() {
        let previous = SystemSampleTime(continuous: 8, awake: 5)
        #expect(SystemSampleTime(continuous: 10, awake: 7).interval(since: previous) == 2)
        #expect(SystemSampleTime(continuous: 11, awake: 7).interval(since: previous) == nil)
        #expect(SystemSampleTime(continuous: 14, awake: 11).interval(since: previous) == nil)
        #expect(previous.interval(since: previous) == nil)
    }

    @Test func processRatesUseMachTicksAndRejectPIDReuse() throws {
        let app = "/Applications/Safari.app"
        let baseline = SystemProcessCounters(app: app, start: 3, cpu: 24_000_000, footprint: 8,
                                             energy: 10, disk: .init(input: 40, output: 20))
        let current = SystemProcessCounters(app: app, start: 3, cpu: 96_000_000, footprint: 10,
                                            energy: 2_000_000_010, disk: .init(input: 140, output: 220))
        let reused = SystemProcessCounters(app: app, start: 4, cpu: 96_000_001, footprint: 1,
                                           energy: 10, disk: .init(input: 200, output: 300))
        let tick = 125.0 / 3 / 1e9
        let cpu = try #require(current.value(for: .cpu, since: baseline, seconds: 2, secondsPerTick: tick))
        #expect(abs(cpu - 1.5) < 0.001)
        #expect(current.value(for: .energy, since: baseline, seconds: 2, secondsPerTick: tick) == 1)
        #expect(current.value(for: .disk, since: baseline, seconds: 2, secondsPerTick: tick) == 150)
        #expect(current.value(for: .memory, since: nil, seconds: nil, secondsPerTick: tick) == 10)
        #expect(reused.value(for: .cpu, since: baseline, seconds: 2, secondsPerTick: tick) == nil)
        #expect(baseline.value(for: .cpu, since: current, seconds: 2, secondsPerTick: tick) == nil)
    }

    @Test func helpersGroupUnderTheOutermostAppAndRanksAreCapped() throws {
        let safari = "/System/Applications/Safari.app"
        let helper = safari + "/Contents/Frameworks/Preview Helper.app/Contents/MacOS/Preview Helper"
        let app = try #require(outerAppPath(helper))
        #expect(app == safari)
        #expect(outerAppPath("/Applications/Editor.APP/Contents/MacOS/editor") == "/Applications/Editor.APP")
        #expect(outerAppPath("/Library/Support/Tools") == nil)
        let ranking = SystemRanking.group([(app, 12), (safari, 13), ("/A.app", 6), ("/B.app", 3), ("/C.app", 3)])
        guard case .readings(let list) = ranking else {
            Issue.record("Expected ranked app readings")
            return
        }
        #expect(list.map(\.id) == [safari, "/A.app", "/B.app"])
        #expect(list.map(\.value) == [25, 6, 3])
    }

    @Test func nettopParsesProcessCSVAndIgnoresUnusableRows() throws {
        let output = """
        ,bytes_out,bytes_in,
        Editor.Helper.42,21,4294967300,
        "Name, ""Beta"".7",2,30,
        utun3,20,100,
        Gone.19,5,,
        Invalid.13,-5,90,
        """
        let rows = try #require(parseNettop(output))
        #expect(rows.count == 2)
        #expect(rows[42] == NettopRow(process: "Editor.Helper", bytes: .init(input: 4_294_967_300, output: 21)))
        #expect(rows[7]?.process == "Name, \"Beta\"")
        #expect(parseNettop("unexpected output") == nil)
    }

    @Test func nettopSkipsNewAndReusedPIDs() {
        let app = "/A.app"
        func process(_ input: UInt64, start: UInt64 = 10) -> NettopProcess {
            NettopProcess(row: NettopRow(process: "A", bytes: .init(input: input, output: 0)), app: app, start: start)
        }
        let previous = NettopSnapshot(time: .init(continuous: 100, awake: 100),
                                      processes: [1: process(10), 2: process(20), 4: process(30)])
        let current = NettopSnapshot(time: .init(continuous: 102, awake: 102),
                                     processes: [1: process(410), 2: process(10_000, start: 11), 3: process(8_000)])
        guard case .readings(let list) = current.ranking(since: previous) else {
            Issue.record("Expected network app readings")
            return
        }
        #expect(list == [SystemAppValue(id: app, value: 200)])
    }

    @Test func batteryCurrentAndMetricFormatting() {
        #expect(BatteryPower.measured(millivolts: 12_000, milliamps: -500) == .measured(draw: 6, isCharging: false))
        #expect(BatteryPower.measured(millivolts: 12_000, milliamps: 4_294_966_796)
                == .measured(draw: 6, isCharging: false))
        #expect(BatteryPower.measured(millivolts: 12_000, milliamps: 500) == .measured(draw: 0, isCharging: true))
        #expect(BatteryPower.measured(millivolts: 0, milliamps: -500) == .unavailable)
        #expect(SystemValueText.percent(1.25).label == "125%")
        #expect(SystemValueText.bytes(0, perSecond: true).label == "0 B/s")
        #expect(SystemValueText.bytes(8_400_000).unit == "MB")
        #expect(SystemValueText.watts(0.13).label == "130 mW")
    }

    @Test func networkCountsPhysicalLinksOnce() {
        #expect(SystemSampler.includesInterface(name: "en0", type: UInt8(IFT_ETHER), flags: IFF_UP))
        #expect(!SystemSampler.includesInterface(name: "bridge0", type: UInt8(IFT_BRIDGE), flags: IFF_UP))
        #expect(!SystemSampler.includesInterface(name: "utun2", type: UInt8(IFT_OTHER), flags: IFF_UP))
        #expect(!SystemSampler.includesInterface(name: "lo0", type: UInt8(IFT_LOOP), flags: IFF_LOOPBACK))
        #expect(!SystemSampler.includesInterface(name: "awdl0", type: UInt8(IFT_ETHER), flags: IFF_UP))
    }

    @Test func historyKeepsTheLastTwelveSamplesAndPreservesGaps() {
        var series = SystemSeries()
        for index in 0..<15 {
            series.append(.disk(.init(input: Double(index), output: 0)))
        }
        series.append(.waitingForBaseline)
        #expect(series.history.count == 12)
        #expect(series.history.first == .some(4))
        #expect(series.history.last == .some(nil))
    }

    @Test func aTrendEndsAtTheRightEdgeAndBreaksAtAGap() {
        let trend = SystemTrend(history: [1, 0.5, nil, 0, 2], peak: 1, capacity: 9)
        let segments = trend.segments(in: CGSize(width: 84, height: 44))
        #expect(segments == [[CGPoint(x: 42, y: 2), CGPoint(x: 52, y: 22)], [CGPoint(x: 72, y: 42), CGPoint(x: 82, y: 2)]])
        // One reading covers the time before it, so it is a short line and not a dot.
        let first = SystemTrend(history: [0.5], peak: 1, capacity: 9)
        #expect(first.segments(in: CGSize(width: 84, height: 44)) == [[CGPoint(x: 72, y: 22), CGPoint(x: 82, y: 22)]])
    }

    @Test func timeSpentClosedIsAGapInTheGraph() {
        var series = SystemSeries()
        for index in 1...12 { series.append(.disk(.init(input: Double(index), output: 0))) }
        series.skip(3)
        #expect(series.history == [4, 5, 6, 7, 8, 9, 10, 11, 12, nil, nil, nil])
        #expect(series.reading.graphValue == 12)
        series.skip(1_000_000)
        #expect(series.history.count == 12 && series.history.allSatisfy { $0 == nil })
        #expect(!series.isWaitingForFirstReading)
    }

    @Test @MainActor func openingAgainShowsTheLastReadingsAndTheFirstOnesComeEarly() async throws {
        let preferences = Preferences(defaults: nil)
        // Without the early second look no opening can be faster than the pace.
        preferences.values.systemOptions.refresh = .relaxed
        let pace = Duration.seconds(preferences.values.systemOptions.refresh.seconds)
        var model = SystemModel(preferences: preferences)
        defer { model.stop() }
        var fastest = Duration.seconds(1000)
        // Other tests keep the main thread busy, so one slow opening says nothing.
        for _ in 0..<10 where fastest >= pace {
            model.stop()
            model = SystemModel(preferences: preferences)
            let start = ContinuousClock.now
            model.setVisible(true)
            try await eventually("The first processor reading") { model.current.reading.graphValue != nil }
            fastest = min(fastest, ContinuousClock.now - start)
        }
        #expect(fastest < pace)
        let last = try #require(model.current.reading.graphValue)
        model.setVisible(false)
        model.setVisible(true)
        #expect(model.current.reading.graphValue == last)
        model.setVisible(false)

        preferences.values.systemOptions.refresh = .responsive
        model.setVisible(true)
        #expect(model.current.isWaitingForFirstReading, "Another pace has another scale")
    }

    /// The rest belongs to macOS or somebody else, cannot be read and only takes time.
    @Test func onlyOwnProcessesAreRead() {
        let own = SystemSampler.ownProcesses()
        #expect(own.contains(getpid()))
        #expect(!own.contains(1))
    }

    @Test func twoLiveSamplesHaveSaneBounds() async throws {
        let pid = getpid()
        let app = "/TestRunner.app"
        let processStart = SystemSampler.now()
        let processClockStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let processBefore = try #require(SystemSampler.process(pid: pid, app: app))
        let processClockStarted = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let first = SystemSampler.capture()
        let cpuStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        // Make the process time measurable independently of background work.
        while clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpuStart < 80_000_000 {}
        let second = SystemSampler.capture()
        let processClockEnding = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        let processAfter = try #require(SystemSampler.process(pid: pid, app: app))
        let processClockEnd = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        // Other tests keep every core busy, so this needs the time around its own two readings.
        let processSeconds = SystemSampler.now().continuous - processStart.continuous
        let seconds = try #require(second.time.interval(since: first.time))
        #expect(seconds > 0)
        guard case .cpu(let cpu) = second.reading(for: .cpu, since: first),
              case .memory(let memory) = second.reading(for: .memory, since: first) else {
            Issue.record("Expected live CPU and memory readings")
            return
        }
        #expect((0...1).contains(cpu.total))
        #expect(abs(cpu.total + cpu.idle - 1) < 0.001)
        #expect((1...Double(memory.total)).contains(memory.used))
        #expect(memory.total == ProcessInfo.processInfo.physicalMemory)

        let processCPU = try #require(processAfter.value(for: .cpu, since: processBefore, seconds: processSeconds,
                                                        secondsPerTick: SystemSampler.secondsPerTick))
        #expect(processCPU > 0 && processCPU < Double(ProcessInfo.processInfo.processorCount))
        // Other tests use the processor between two readings, so the truth lies between the closest and the widest pair.
        let least = Double(processClockEnding - processClockStarted) / 1e9, most = Double(processClockEnd - processClockStart) / 1e9
        #expect((least - 0.03...most + 0.03).contains(processCPU * processSeconds))
        #expect(processAfter.footprint > 0)
        let firstInterfaces = try #require(first.interfaces)
        let secondInterfaces = try #require(second.interfaces)
        if !Set(firstInterfaces.keys).isDisjoint(with: secondInterfaces.keys) {
            let rate = try #require(second.reading(for: .network, since: first).graphValue)
            #expect((0...50e9).contains(rate))
        }
        if let firstDisks = first.disks, let secondDisks = second.disks,
           !Set(firstDisks.keys).isDisjoint(with: secondDisks.keys) {
            let rate = try #require(second.reading(for: .disk, since: first).graphValue)
            #expect((0...50e9).contains(rate))
        }
        if case .measured(let power, _)? = second.energy?.battery { #expect((0...500).contains(power)) }
    }
}


extension SystemTests {
    @Test func resourceOptionsKeepAtLeastOneReadingAndNormalizeOrder() {
        var options = SystemOptions()
        options.order = [.network, .network, .energy]
        #expect(options.readings == [.network, .energy, .cpu, .memory, .disk])
        options.move(.energy, by: -1)
        options.setShown(.cpu, false)
        #expect(options.readings == [.energy, .network, .memory, .disk])
        #expect(options.first == .energy)
        #expect(options.right == .energy)

        for resource in [SystemResource.energy, .network, .disk, .memory] { options.setShown(resource, false) }
        #expect(options.readings == [.memory])
        #expect(options.right == .memory)
    }

    @Test func oldAndPartialSystemOptionsUseTheNewDefaults() throws {
        let old = Data(#"{"systemOptions":{},"hoverDelay":0.4}"#.utf8)
        #expect(Preferences.decode(old).systemOptions == SystemOptions())
        #expect(Preferences.decode(old).hoverDelay == 0.4)

        let partial = Data(#"{"systemOptions":{"closedLeft":"memory","refresh":6,"networkUnit":"bits"}}"#.utf8)
        let restored = Preferences.decode(partial)
        #expect(restored.systemOptions.left == .memory)
        #expect(restored.systemOptions.refresh == .relaxed)
        #expect(restored.systemOptions.networkUnit == .bits)
        #expect(restored.systemOptions.topApps == 3)
        let saved = try #require(Preferences.encode(restored))
        #expect(Preferences.decode(saved).systemOptions == restored.systemOptions)
    }

    @Test func warningThresholdUsesStableUnitsAndIgnoresMissingData() {
        var options = SystemOptions()
        let reading = SystemReading.network(SystemRate(input: 900_000, output: 200_000))
        options.warnings[SystemResource.network.rawValue] = 1_000_000
        #expect(options.warns(for: .network, reading: reading))
        #expect(!options.warns(for: .network, reading: .unavailable))
        #expect(!options.warns(for: .disk, reading: reading))
        options.networkUnit = .bits
        #expect(options.warns(for: .network, reading: reading))
        #expect(options.value(for: .network, amount: 1_000_000).label == "8 Mb/s")
        #expect(options.thresholdScale(for: .network).divisor == 125_000)
    }

    @Test func closedPlanSamplesOnlySelectedCountersAtAnUnhurriedPace() throws {
        var options = SystemOptions()
        #expect(SystemSamplingPlan.make(options: options, visible: false, whileClosed: false) == nil)
        options.closedRight = .memory
        options.closedLeft = .network
        let closed = try #require(SystemSamplingPlan.make(options: options, visible: false, whileClosed: true))
        #expect(closed.resources == [.memory, .network])
        #expect(closed.seconds == 5)
        #expect(!closed.includeApps)
        let sample = SystemSampler.capture(resources: closed.resources, expanded: closed.expanded,
                                           includeApps: closed.includeApps)
        #expect(sample.cpu == nil)
        #expect(sample.energy == nil)
        #expect(sample.disks == nil)
        #expect(sample.freeDiskSpace == nil)
        #expect(sample.memory?.pressure == nil)
        #expect(sample.processes.isEmpty)

        options.refresh = .relaxed
        options.appCount = 0
        let visible = try #require(SystemSamplingPlan.make(options: options, visible: true, whileClosed: false))
        #expect(visible.resources == Set(SystemResource.allCases))
        #expect(visible.seconds == 6)
        #expect(!visible.includeApps)
    }

    @Test @MainActor func preferencesStartAndStopCompactSampling() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.systemOptions.closedRight = .memory
        let model = SystemModel(preferences: preferences)
        model.start()
        defer { model.stop() }
        #expect(model.plan == nil)
        preferences.values.compactOrder = [.system]
        try await eventually("Closed memory reading should arrive") { model.compact != nil }
        #expect(model.plan?.resources == [.memory])
        #expect(model.plan?.includeApps == false)

        preferences.values.compactOrder = []
        #expect(model.compact == nil)
        try await eventually("Closed sampling should stop") { model.plan == nil }

        model.setVisible(true)
        try await eventually("Visible CPU readings should arrive") { model.current.reading.graphValue != nil }
        #expect(model.plan?.expanded == true)
        model.setVisible(false)
        #expect(model.plan == nil)
    }

    @Test @MainActor func theClosedNotchReadsNothingWhileTheDisplayIsOff() {
        let preferences = Preferences(defaults: nil), displays = NotificationCenter()
        preferences.values.compactOrder = [.system]
        let model = SystemModel(preferences: preferences, displays: displays)
        model.start()
        #expect(model.plan != nil)
        displays.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        #expect(model.plan == nil)
        displays.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(model.plan != nil)
        model.stop()
        displays.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        #expect(model.plan == nil)
    }

    @Test @MainActor func demoPreviewAndClosedReadingUseTheSameOptions() throws {
        let preferences = Preferences(defaults: nil)
        let model = SystemModel(preferences: preferences)
        model.loadDemo()
        model.start()
        model.setVisible(true)
        #expect(model.plan == nil)
        #expect(model.compact == nil)
        preferences.values.systemOptions.opensTo = .network
        preferences.values.systemOptions.refresh = .relaxed
        preferences.values.systemOptions.closedRight = .network
        preferences.values.systemOptions.closedLeft = .cpu
        preferences.values.systemOptions.networkUnit = .bits
        preferences.values.systemOptions.warnings["network"] = 1e6
        preferences.values.compactOrder = [.system]
        #expect(model.resource == .network)
        #expect(model.current.history.count == 4)
        let compact = try #require(model.compact)
        #expect(compact.leading == "CPU 32%")
        #expect(compact.text.hasPrefix("Net "))
        #expect(compact.text.hasSuffix("Mb/s"))
        #expect(compact.tint == Theme.orange)
        #expect(compact.spokenText.hasPrefix("CPU 32%, Network "))
        #expect(compact.spokenText.hasSuffix("above warning level"))
    }

    @Test func systemOptionsTravelWithASetup() throws {
        var preferences = PreferenceValues()
        preferences.systemOptions.hidden = [.energy, .disk]
        preferences.systemOptions.networkUnit = .bits
        preferences.systemOptions.closedRight = .network
        preferences.systemOptions.warnings["network"] = 1e6
        preferences.systemOptions.appCount = 2
        let setup = Setup(name: "System readings", fields: preferences.fields)
        let imported = try SetupFile(SetupFile(setup).data)
        var other = PreferenceValues()
        other.systemOptions.closedLeft = .memory
        #expect(other.setting(imported.fields).systemOptions == preferences.systemOptions)
    }

    @Test @MainActor func firstReadingUsesOneNoticeInEitherSize() {
        let sizes: [ActivitySize] = [.half, .full]
        for size in sizes {
            let width = size == .half ? Theme.halfWidth : Theme.fullWidth
            let screen = Screen(name: "System before the first reading", size: CGSize(width: width, height: Theme.contentHeight)) {
                AnyView(SystemView(model: SystemModel(), size: size))
            }
            let items = screen.items()
            let reading = items.filter { $0.label.hasPrefix("Loading") || $0.value.hasPrefix("Loading") }
            #expect(reading.count == 1)
            #expect(!items.contains { $0.label == "Top apps" || $0.value == "Top apps" })
        }
    }

    @Test @MainActor func heroAndTrendHaveSpokenValues() {
        let items = Screen.panel("System readings") { $0.state.solo = .system }.items()
        #expect(items.contains { $0.label == "CPU" && $0.value == "32%" })
        #expect(items.contains { $0.label == "Last 24 seconds" && $0.value == "8% to 58%" })
        #expect(!items.contains { $0.label.hasPrefix("Idle") || $0.value.hasPrefix("Idle") })
    }

    @Test func batteryHealthRejectsMissingValuesAndExposesCycles() {
        let health = BatteryHealth(nominalCapacity: 4_750, designCapacity: 5_000, cycleCount: 82)
        #expect(health.capacity == 0.95)
        #expect(health.cycles == 82)
        #expect(health.label == "95% health · 82 cycles")
        #expect(BatteryHealth(nominalCapacity: 1, designCapacity: 0, cycleCount: -1).label == nil)
    }
}
