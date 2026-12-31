import AppKit

/// Times a launch from the moment macOS made the process. `scripts/measure.sh` runs it with an empty home folder.
/// Nothing reaches the screen: the island is drawn into a picture, and shortcuts and the menu bar icon are left out.
@MainActor
final class LaunchReport {
    private struct Mark { var name: String; var wall: Double; var work: Double }

    private var marks: [Mark] = []
    private var turns: [(wall: Double, work: Double)] = []
    private var turnStart: (wall: Double, work: Double)?
    private var observer: CFRunLoopObserver?

    /// nil when this is somebody's real home folder.
    init?(home: String) {
        guard URL.homeDirectory.standardizedFileURL.path == URL(filePath: home).standardizedFileURL.path,
              getpwuid(getuid()).map({ String(cString: $0.pointee.pw_dir) }) != home else { return nil }
        mark("code loaded")
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, 0) { [weak self] _, activity in
            MainActor.assumeIsolated { self?.turn(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    func beginTurn() { turnStart = (Self.sinceStart, Self.mainWork) }

    func mark(_ name: String) { marks.append(Mark(name: name, wall: Self.sinceStart, work: Self.mainWork)) }

    func draw(_ panels: [NSPanel]) {
        for panel in panels {
            guard let view = panel.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.layoutSubtreeIfNeeded()
            view.cacheDisplay(in: view.bounds, to: picture)
        }
        mark("island drawn")
    }

    /// Quiet means under 2 percent of one core for a second.
    func printWhenIdle() {
        Task.detached {
            var last = Self.allWork, quiet = 0, rounds = 0
            while quiet < 4, rounds < 80 {
                try? await Task.sleep(for: .milliseconds(250))
                let now = Self.allWork
                quiet = now - last < 5 ? quiet + 1 : 0
                last = now
                rounds += 1
            }
            await self.finish(isIdle: quiet == 4)
        }
    }

    private func finish(isIdle: Bool) {
        mark(isIdle ? "idle, seen a second later" : "still busy after 20 s")
        var parts = marks.map { String(format: "%@|%.0f|%.0f", $0.name, $0.wall, $0.work) }
        parts.append(String(format: "all threads|%.0f|", Self.allWork))
        // The two longest visits to the main thread. It answers nothing meanwhile.
        for (name, turn) in zip(["longest turn", "second longest turn"], turns.sorted { $0.wall > $1.wall }) {
            parts.append(String(format: "%@|%.0f|%.0f", name, turn.wall, turn.work))
        }
        parts.append(String(format: "memory MB, nothing opened yet|%.1f|", Self.memory))
        print(parts.joined(separator: "\n"))
        exit(0)
    }

    private func turn(_ activity: CFRunLoopActivity) {
        guard activity == .beforeWaiting else { return beginTurn() }
        if let turnStart { turns.append((Self.sinceStart - turnStart.wall, Self.mainWork - turnStart.work)) }
        turnStart = nil
    }

    // MARK: Clocks, all in milliseconds

    private static var sinceStart: Double {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        sysctl(&name, 4, &info, &size, nil, 0)
        let start = info.kp_proc.p_un.__p_starttime
        return Date.now.timeIntervalSince1970 * 1000 - Double(start.tv_sec) * 1000 - Double(start.tv_usec) / 1000
    }

    /// Processor time, so other busy apps do not count.
    private static var mainWork: Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }
    private nonisolated static var allWork: Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6 }

    /// What Activity Monitor shows.
    private static var memory: Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return Double(info.phys_footprint) / 1_048_576
    }
}
