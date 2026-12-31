import AppKit
import SwiftUI
@testable import JPYKit

extension Check {
    /// Each key is timed twice: what it costs the main thread itself, and what drawing the answer costs once it is there. Ranking the clipboard happens elsewhere.
    /// A Mac that has been busy for long slows its cores to a third, so the speed is printed as well.
    func keys(rounds: Int = 9) async {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        (1...12).forEach { services.preferences.values.addSetup(named: "Setup \($0)") }
        services.quick.setApps((0..<600).map { AppEntry(name: "Some Vendor Application \($0) Pro", path: "/Applications/\($0).app", version: nil) })
        let source = ClipboardSource(bundleID: "com.apple.mail", name: "Mail")
        services.clipboard.finder.update((0..<10_000).map {
            ClipboardItem(id: "\($0)", kind: .text, text: "Copy number \($0), with a sentence that is about as long as most things people copy in a day. Ref \($0 * 7)",
                          source: source, date: Date() - Double($0) * 60)
        })
        services.state.phase = .open
        services.state.tall = .quick
        let host = NSHostingView(rootView: NotchRootView(services: services))
        host.frame = CGRect(x: 0, y: 0, width: 760, height: 440)
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: 760, height: 440), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func time(_ work: () -> Void) -> Double {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            work()
            return Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6
        }
        func used() -> (cycles: Double, time: Double) {
            var info = rusage_info_v4(), base = mach_timebase_info()
            mach_timebase_info(&base)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
            return (Double(info.ri_cycles), Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom))
        }
        /// Processor time, so other work on the machine counts less. The middle of all rounds.
        func measure(_ name: String, _ texts: [String], _ type: (String) -> Void, answer: () async -> Void = {}) async -> Double {
            let keys = texts.flatMap { text in text.indices.map { String(text[...$0]) } }
            var times = keys.map { _ in (key: [Double](), answer: [Double]()) }
            for _ in 0..<rounds {
                for (index, key) in keys.enumerated() {
                    times[index].key.append(time { type(key); host.layoutSubtreeIfNeeded() })
                    // All the main thread does until the answer is drawn, whoever asks for the drawing.
                    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    await answer()
                    host.layoutSubtreeIfNeeded()
                    times[index].answer.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6)
                }
            }
            func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
            let results = keys.indices.map { (name: keys[$0], key: middle(times[$0].key), answer: middle(times[$0].answer)) }.sorted { max($0.key, $0.answer) > max($1.key, $1.answer) }
            for result in results.prefix(6) { print("\(name) “\(result.name)” key \(result.key) ms, answer \(result.answer) ms") }
            return max(results[0].key, results[0].answer)
        }
        let before = used()
        let quick = await measure("Search", ["vendor pro", "smvnd", "join design", "use setup", "5 km in mi", "12*3", ":heart", "qzxw print"], { services.quick.query = $0 })
        services.state.tall = .clipboard
        host.layoutSubtreeIfNeeded()
        let finder = services.clipboard.finder
        let copies = await measure("Clipboard", ["ref 69993", "copy number", "zzzz"], { finder.query = $0 }, answer: finder.settled)
        var cleared: [Double] = []
        for _ in 0..<rounds {
            finder.query = "zzzz"
            await finder.settled()
            host.layoutSubtreeIfNeeded()
            cleared.append(time { finder.query = ""; host.layoutSubtreeIfNeeded() })
        }
        let back = cleared.sorted()[rounds / 2]
        print("Clipboard, all of it back after nothing was found: \(back) ms")
        let after = used()
        print("Speed \((after.cycles - before.cycles) / (after.time - before.time)) GHz")
        expect("every key fits a frame of 16 ms", max(quick, copies, back) < 16)
        withExtendedLifetime(window) {}
    }
}
