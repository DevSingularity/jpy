import AppKit
import SwiftUI
@testable import JPYKit

/// No calendar of the person at the Mac is read.
private struct NoEvents: EventReading {
    func access() async -> CalendarAccess { .granted }
    func requestAccess() async {}
    func calendars() async -> CalendarList { CalendarList() }
    func events(in interval: DateInterval) async -> [CalendarEvent] { [] }
    func add(_ event: NewEvent, to calendarID: String?) async throws {}
    func syncAccounts() async {}
}

/// Components that really work, in the empty home folder of this check, with a pasteboard of their own.
@MainActor
func realServices() -> (services: Services, pasteboard: NSPasteboard) {
    let preferences = Preferences(defaults: nil), pasteboard = NSPasteboard.withUniqueName()
    let clipboard = ClipboardModel(preferences: preferences, folder: folder.appending(path: "clipboard"), pasteboard: pasteboard, quiet: { mode == "real-typing" ? 0 : 600 }, playSound: {})
    return (Services(preferences: preferences, calendar: CalendarModel(preferences: preferences, reader: NoEvents()),
                     timer: TimerModel(preferences: preferences, defaults: nil), clipboard: clipboard), pasteboard)
}

/// What one state may cost. Room for a busy Mac, not for a new timer.
struct Budget { var wakeups: Double, cpu: Double }

extension Check {
    /// Real components, one state for each process: `real-closed-timer`, `real-open-notes`, `real-window-clocks`, `real-away-system`.
    static let costs: [String: Budget] = [
        "real-nothing": Budget(wakeups: 0.3, cpu: 0.05),
        // As it comes, with nobody at the Mac, with somebody typing, and with the display off.
        "real-default": Budget(wakeups: 1.5, cpu: 0.1),
        "real-typing": Budget(wakeups: 8, cpu: 0.3),
        "real-away": Budget(wakeups: 0.3, cpu: 0.05),
        // One text that changes every second takes three to seven wake-ups in any app, and an open notch looks five times a second where the pointer is.
        "real-closed-timer": Budget(wakeups: 9, cpu: 0.6),
        "real-open-timer": Budget(wakeups: 18, cpu: 1.2),
        "real-window-timer": Budget(wakeups: 12, cpu: 1),
    ]

    func real(_ mode: String) async {
        let parts = mode.split(separator: "-").map(String.init), place = parts[1], activity = parts.count > 2 ? ActivityID(rawValue: parts[2]) : nil
        services.preferences.values = {
            var values = PreferenceValues()
            guard activity != nil || place == "nothing" else { return values }
            (values.pages, values.pinned, values.compactOrder, values.clipboardShortcut) = ([Page(left: .timer)], [], [], nil)
            if let activity, activity == .script {
                values.scriptOptions.commands = [ScriptCommand(name: "Date", command: "date")]
                values.scriptOptions.minutes = 1
            }
            if let activity, place != "window" { values.pages = [Page(left: activity)] }
            if let activity, ["closed", "away"].contains(place) { values.compactOrder = [activity] }
            return values
        }()
        if activity == .timer { services.timer.setDuration(3600); services.timer.startTimer() }
        if arguments.contains("stopwatch") { services.timer.mode = .stopwatch; services.timer.startStopwatch() }
        services.start()
        controller.start()
        var windows: StandaloneWindows?
        if place == "open" { await open() }
        if place == "window", let activity {
            windows = makeWindows()
            windows?.show(activity)
        }
        if place == "away" {
            await wait(3)
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        }
        // Past the start, the rehearsal and the first readings.
        await wait(12)
        await cost(mode, seconds: arguments.count > 3 ? Double(arguments[3])! : 40)
        if place == "open" { expect("it stayed open", isOpen) }
        windows?.open.keys.forEach { windows?.close($0) }
    }

    func cost(_ mode: String, seconds: Double, isSecondLook: Bool = false) async {
        let before = Usage.now(), start = CACurrentMediaTime()
        await wait(seconds)
        // A busy Mac wakes this check late.
        let after = Usage.now(), used = after.since(before, seconds: CACurrentMediaTime() - start)
        let line = String(format: "%@: %.3f%% CPU, %.2f wake-ups a second, %.2f mW, %.1f KB written, %.1f MB, shows \"%@\"", mode.padding(toLength: 24, withPad: " ", startingAt: 0),
                          used.cpu, used.wakeups, used.milliwatts, used.kilobytesWritten, after.megabytes, services.compactItems.map(\.text).joined(separator: " "))
        guard let budget = Self.costs[mode] else { return print("  cost  " + line) }
        let isWithin = used.wakeups <= budget.wakeups && used.cpu <= budget.cpu
        // A busy Mac wakes every app now and then. A forgotten timer is still there the second time.
        guard isWithin || isSecondLook else {
            print("  again " + line)
            return await cost(mode, seconds: seconds, isSecondLook: true)
        }
        expect(line, isWithin, "may take \(budget.cpu)% and \(budget.wakeups), twice in a row")
    }
}

struct Usage {
    var cpu = 0.0, wakeups = 0.0, joules = 0.0, written = 0.0, megabytes = 0.0

    static func now() -> Usage {
        var info = rusage_info_v6()
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0) } }
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Usage(cpu: Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e9,
                     wakeups: Double(info.ri_pkg_idle_wkups + info.ri_interrupt_wkups), joules: Double(info.ri_energy_nj) / 1e9,
                     written: Double(info.ri_diskio_byteswritten), megabytes: Double(info.ri_phys_footprint) / 1_048_576)
    }

    /// In percent of one core, for each second, and the disk in all.
    func since(_ before: Usage, seconds: Double) -> (cpu: Double, wakeups: Double, milliwatts: Double, kilobytesWritten: Double) {
        ((cpu - before.cpu) / seconds * 100, (wakeups - before.wakeups) / seconds, (joules - before.joules) / seconds * 1000, (written - before.written) / 1024)
    }
}

// MARK: A day of use

extension Check {
    /// Thousands of copies, large pictures, a long script and many openings, all in about a minute. Afterwards jpy has to be about as small as after its first opening.
    func day() async {
        services.preferences.values.pages.append(Page(left: .prompter))
        services.start()
        controller.start()
        await wait(4)
        let windows = makeWindows()
        // Fonts, symbols and the first drawing of every screen stay for good, so they count as the start.
        await useEverything(windows)
        for _ in 0..<3 { await copyPicture() }
        await rest()
        let start = usage().megabytes
        print(String(format: "  after everything was opened once: %.1f MB", start))
        for part in 1...4 {
            for number in 0..<1000 {
                pasteboard.clearContents()
                pasteboard.setString("Copy \(part) \(number) " + String(repeating: "of a text somebody took along ", count: number % 40), forType: .string)
                services.clipboard.checkNow()
                if number.isMultiple(of: 25) { await wait(0.001) }
            }
            for _ in 0..<8 { await copyPicture() }
            services.prompter.text = String(repeating: "A long script goes on and on. ", count: 8000 + part)
            for _ in 0..<40 {
                controller.show(on: laptop)
                state.pageIndex = Int.random(in: 0..<services.preferences.values.pages.count)
                await wait(0.03)
                controller.close()
                await wait(0.01)
            }
            await useEverything(windows)
            await rest()
            print(String(format: "  after part %d of the day: %.1f MB, %d copies", part, usage().megabytes, services.clipboard.items.count))
        }
        let end = usage().megabytes
        expect(String(format: "a day of use: %.1f MB, then %.1f MB", start, end), end - start < 15, "grew by \(end - start) MB")
        // SwiftUI lets go of the last Settings window only when the next one is made.
        expect("no window left", NSApp.windows.filter { $0 is StandalonePanel }.count + max(0, NSApp.windows.filter { $0 is SettingsWindow }.count - 1) == 0, "\(NSApp.windows.map { type(of: $0) })")
        leaks()
    }

    private func copyPicture() async {
        let wide = 3000, high = 2000
        guard let context = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        for _ in 0..<60 {
            context.setFillColor(CGColor(red: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1))
            context.fill([CGRect(x: .random(in: 0...2500), y: .random(in: 0...1500), width: 500, height: 500)])
        }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        ("Boarding gate 7" as NSString).draw(at: CGPoint(x: 200, y: 900), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 200), .backgroundColor: NSColor.white])
        NSGraphicsContext.current = nil
        pasteboard.clearContents()
        pasteboard.setData(context.makeImage().flatMap { $0.encoded(as: .png, quality: 1) } ?? Data(), forType: .png)
        await services.clipboard.caughtUp()
    }

    /// The parts of a day, so one of them can be looked at alone: `real-use-settings`.
    private func use(_ part: String, _ windows: StandaloneWindows) async {
        switch part {
        case "notch":
            for index in services.preferences.values.pages.indices { await open { $0.pageIndex = index }; controller.close(); await wait(0.1) }
        case "search":
            await open { $0.tall = .quick }
            for query in ["a", "se", "12 * 4", ":heart", "note"] { services.quick.query = query; await wait(0.1) }
            services.quick.query = ""
        case "clipboard":
            await open { $0.tall = .clipboard }
            for _ in 0..<12 { services.clipboard.finder.move(by: 1); await wait(0.03) }
        case "windows":
            for activity in ActivityID.allCases where activity != .mirror && activity != .weather {
                windows.show(activity)
                await wait(0.05)
                windows.close(activity)
            }
        case "pictures": for _ in 0..<3 { await copyPicture() }
        case "settings": await useSettings()
        default: fatalError(part)
        }
        await closed()
    }

    private func useEverything(_ windows: StandaloneWindows) async {
        for part in ["notch", "search", "clipboard", "windows", "settings"] { await use(part, windows) }
    }

    private func useSettings() async {
        // Never ordered in: macOS pulls a window with a title bar onto a real display.
        let sample = Services(preferences: Preferences(defaults: nil), isDemo: true), navigation = SettingsNavigation()
        sample.loadDemo()
        let settings = SettingsWindow(services: sample, navigation: navigation)
        for section in [SettingsSection.pages, .library, .appearance] {
            navigation.section = section
            await wait(0.05)
            guard let view = settings.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.layoutSubtreeIfNeeded()
            // They come one after another, and their memory counts here.
            await wait(0.05)
            for _ in 0..<100 where Showroom.waiting > 0 { await wait(0.05) }
            view.cacheDisplay(in: view.bounds, to: picture)
        }
        settings.close()
    }

    /// One part once, then five times more.
    func one(_ part: String) async {
        services.start()
        controller.start()
        await wait(4)
        let windows = makeWindows()
        var sizes = [usage().megabytes]
        for rounds in [1, 5] {
            for _ in 0..<rounds { await use(part, windows) }
            await rest()
            sizes.append(usage().megabytes)
        }
        if part == "pictures" { expect("the words in a picture are found", services.clipboard.items.first?.found?.contains("Boarding gate 7") == true, services.clipboard.items.first?.found ?? "nothing") }
        malloc_zone_pressure_relief(nil, 0)
        sizes.append(usage().megabytes)
        print("  use   \(part): " + zip(["started", "used once", "six times", "free memory given back"], sizes).map { String(format: "%@ %.1f MB", $0, $1) }.joined(separator: ", "))
        // Time to look at it with heap or vmmap.
        if arguments.count > 3 { await wait(Double(arguments[3])!) }
    }

    private func rest() async {
        await services.clipboard.picturesRead()
        await wait(3)
    }

    /// macOS looks through the memory of this process for blocks nothing points to.
    private func leaks() {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/leaks")
        process.arguments = ["\(getpid())"]
        (process.standardOutput, process.standardError) = (pipe, FileHandle.nullDevice)
        guard (try? process.run()) != nil else { return print("  skip  leaks is not there") }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        try? text.write(to: folder.appending(path: "leaks.txt"), atomically: true, encoding: .utf8)
        guard let line = text.split(separator: "\n").first(where: { $0.contains(" total leaked bytes") }), let bytes = line.split(separator: " ").compactMap({ Int($0) }).last
        else { return print("  skip  leaks gave no answer") }
        // macOS leaks a few small blocks of its own in every app.
        let own = text.split(separator: "\n").filter { $0.contains("JPYKit.") }
        expect("nothing of jpy is leaked, and \(bytes / 1024) KB by macOS", own.isEmpty && bytes < 100_000, own.prefix(5).joined(separator: "\n") + line)
    }
}
