import AppKit
import SwiftUI
@testable import JPYKit

// MARK: What it costs

func usage() -> (cpu: Double, wakeups: UInt64, megabytes: Double) {
    var info = rusage_info_v4()
    withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { _ = proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    let ticks = Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom)
    return (ticks / 1e9, info.ri_pkg_idle_wkups + info.ri_interrupt_wkups, Double(info.ri_phys_footprint) / 1_048_576)
}

extension Check {
    /// With sample data nothing is read, so a real jpy takes more. `system` is the check with real readings.
    func idle(_ what: String, seconds: Double = 60) async {
        services.preferences.values.compactOrder = []
        switch what {
        case "clocks": services.preferences.values.compactOrder = [.clocks]; services.clocks.start()
        case "timer": services.preferences.values.compactOrder = [.timer]; services.timer.startTimer()
        case "open": fill()
        default: break
        }
        controller.start()
        if what == "open" { await open() }
        await wait(5)
        let before = usage()
        await wait(seconds)
        let after = usage()
        print(String(format: "%@, sample data: %.3f%% CPU, %.1f wakeups a second, %.1f MB, shows \"%@\"", what, (after.cpu - before.cpu) / seconds * 100,
                     Double(after.wakeups - before.wakeups) / seconds, after.megabytes, services.compactItems.map(\.text).joined(separator: " ")))
    }

    /// The one component that reads all the time, with this Mac's real numbers and app icons.
    func system() async {
        services.preferences.values.compactOrder = []
        ActivityID.allCases.filter { ![.countdown, .system].contains($0) }.forEach { services.model(for: $0).loadDemo() }
        controller.start()
        // Past the rehearsal of the first opening.
        await wait(4)
        let closed = usage().megabytes
        await open { $0.solo = .system }
        services.system.setVisible(true)
        await wait(4)
        let before = usage(), seconds = 30.0
        var memory: [Double] = []
        // Drawing on the graphics processor takes memory for only a second, so one look at the end can miss it.
        for _ in 0..<Int(seconds * 4) { await wait(0.25); memory.append(usage().megabytes) }
        let after = usage()
        let cpu = (after.cpu - before.cpu) / seconds * 100, most = memory.max() ?? 0
        services.system.setVisible(false)
        controller.close()
        await wait(10)
        let left = usage().megabytes
        print(String(format: "System with real readings: closed %.1f MB, open %.2f%% CPU and %.1f to %.1f MB, closed again %.1f MB", closed, cpu, memory.min() ?? 0, most, left))
        expect("System open takes under 3% of a core", cpu < 3, "\(cpu)")
        expect("and under 25 MB more than closed", most - closed < 25, "\(most - closed)")
        expect("and gives most of it back", left - closed < 15, "\(left - closed)")
    }

    func rounds() async {
        fill()
        controller.start()
        await wait(1)
        for round in 1...200 {
            controller.show(on: laptop)
            state.pageIndex = round % services.preferences.values.pages.count
            await wait(0.12)
            controller.close()
            await wait(0.08)
            if [20, 50, 100, 200].contains(round) {
                await wait(2)
                print(String(format: "memory after %d rounds: %.1f MB, %d windows", round, usage().megabytes, visible.count))
            }
        }
    }

    /// Every component as a window, opened and closed 50 times.
    func memory() async {
        fill()
        controller.start()
        let windows = makeWindows()
        for activity in ActivityID.allCases {
            windows.show(activity)
            await wait(0.3)
            windows.close(activity)
        }
        await wait(2)
        let start = usage().megabytes
        print(String(format: "all windows opened once: %.1f MB", start))
        for activity in ActivityID.allCases {
            let before = usage().megabytes
            for _ in 0..<50 {
                windows.show(activity)
                await wait(0.03)
                windows.close(activity)
                await wait(0.01)
            }
            await wait(1)
            let after = usage().megabytes, left = NSApp.windows.filter { $0 is StandalonePanel }.count
            expect("\(activity.title) 50 times" + String(format: ": %.1f MB, then %.1f MB", before, after), left < 3, "\(left) panels left")
        }
        await wait(3)
        // One component alone can look large, because macOS takes memory back late.
        let end = usage().megabytes
        expect(String(format: "at the end: %.1f MB", end), end - start < 10)
    }

    /// The first opening of a fresh process, without and with a rest before it, then the first after a wake.
    func launch() async {
        fill()
        controller.start()
        await wait(arguments.count > 3 ? Double(arguments[3])! : 4)
        let passes = Passes()
        await passes.open(self, "first after launch")
        for _ in 0..<3 { await passes.open(self, "next") }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] { center.post(name: name, object: nil) }
        await wait(2)
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] { center.post(name: name, object: nil) }
        await passes.open(self, "first after a wake, at once")
        await passes.open(self, "next")
        await wait(10)
        await passes.open(self, "after 10 seconds of rest")
    }

    func opening() async {
        fill()
        controller.start()
        await wait(3)
        let passes = Passes()
        var results: [Passes.Opening] = []
        for _ in 0..<30 { results.append(await passes.open(self)) }
        print("longest pass of each opening, ms of work: " + results.map { String(format: "%.1f", $0.longest) }.joined(separator: " "))
        print("the same on the clock: " + results.map { String(format: "%.1f", $0.longestOnTheClock) }.joined(separator: " "))
        let later = results.dropFirst().map(\.longest).sorted()
        print(String(format: "first %.1f ms, the others median %.1f ms, worst %.1f ms", results[0].longest, later[14], later[28]))
    }
}

/// Processor time of the calling thread. Unlike the clock it does not grow when other apps are busy.
private func worked() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }

/// The work of the main thread between two rests of the run loop. A covered window gets no display frames, so this is work, not frame rate.
@MainActor
final class Passes {
    struct Opening { var longest = 0.0, total = 0.0, longestOnTheClock = 0.0 }
    private var opening = Opening(), start = (work: worked(), clock: CACurrentMediaTime())

    init() {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, Int.max) { [weak self] _, activity in
            MainActor.assumeIsolated {
                if activity == .afterWaiting { self?.begin() }
                if activity == .beforeWaiting { self?.end() }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func begin() { start = (worked(), CACurrentMediaTime()) }

    private func end() {
        let work = worked() - start.work
        opening.longest = max(opening.longest, work)
        opening.total += work
        opening.longestOnTheClock = max(opening.longestOnTheClock, (CACurrentMediaTime() - start.clock) * 1000)
        begin()
    }

    @discardableResult
    func open(_ check: Check, _ name: String? = nil) async -> Opening {
        opening = Opening()
        begin()
        check.controller.show(on: check.laptop)
        await check.wait(0.5)
        let result = opening
        if let name { print(String(format: "%@: longest pass %.1f ms of work (%.1f ms on the clock), %.1f ms in all", name, result.longest, result.longestOnTheClock, result.total)) }
        check.controller.close()
        await check.wait(0.6)
        return result
    }
}
