import AppKit
import Testing
@testable import JPYKit

/// What rests while nobody looks. The numbers are in docs/PERFORMANCE.md, and scripts/livecheck.sh --measure checks them.
@MainActor @Suite struct EnergyTests {
    // MARK: Clipboard

    @Test func theClipboardLooksOftenOnlyAfterAKeyOrAClick() {
        #expect(ClipboardWatcher.interval(quietFor: 0.5) == 0.2)
        #expect(ClipboardWatcher.interval(quietFor: 10) == 1)
        #expect(ClipboardWatcher.interval(quietFor: 600) == 2)
    }

    /// Somebody comes back, copies one thing and then the next.
    @Test func twoCopiesAfterAQuietTimeAreBothKept() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        var quiet = 30.0, seen: [String] = []
        let watcher = ClipboardWatcher(pasteboard: pasteboard, quiet: { quiet }) { board, _ in
            seen.append(board.string(forType: .string) ?? "")
            return true
        }
        watcher.start()
        defer { watcher.stop() }
        // The click that selects comes first, and the copy a good second later.
        quiet = 0
        try await Task.sleep(for: .seconds(1.4))
        for text in ["one", "two"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            try await eventually("\(text) was seen") { seen.last == text }
        }
        #expect(seen == ["one", "two"])
    }

    // MARK: Out of sight

    @Test func nothingIsReadForAClosedNotchNobodyCanSee() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.compactOrder = [.system, .clocks, .timer]
        let system = SystemModel(preferences: preferences), clocks = ClocksModel(preferences: preferences), timer = TimerModel(preferences: preferences, defaults: nil)
        let models: [any ActivityModel] = [system, clocks, timer]
        for model in models { model.start() }
        defer { for model in models { model.stop() } }
        timer.startTimer()
        #expect(system.plan != nil && clocks.isTicking && timer.isTicking)
        preferences.isNotchSeen = false
        try await eventually("all of them rest") { system.plan == nil && !clocks.isTicking && !timer.isTicking }
        #expect(timer.countdown.isRunning, "the timer itself goes on")
        preferences.isNotchSeen = true
        try await eventually("and go on") { system.plan != nil && clocks.isTicking && timer.isTicking }
    }

    @Test func theClosedNotchAsksLessOftenInLowPowerMode() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.savesPower = false
        preferences.values.compactOrder = [.system]
        let system = SystemModel(preferences: preferences)
        system.start()
        defer { system.stop() }
        #expect(system.plan?.seconds == 5)
        preferences.savesPower = true
        try await eventually("slower") { system.plan?.seconds == 15 }
        system.setVisible(true)
        #expect(system.plan?.seconds == system.options.refresh.seconds, "somebody looks at it")
    }

    /// Opened over a full screen app, everything on the page is seen again.
    @Test func whatIsOnScreenIsReadAllTheSame() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.isNotchSeen = false
        let system = SystemModel(preferences: preferences)
        system.start()
        defer { system.stop() }
        #expect(system.plan == nil)
        system.setVisible(true)
        #expect(system.plan?.expanded == true)
    }

    @Test func theNotchKnowsWhenNobodyIsThere() async throws {
        TestWindows.refusesOtherProcesses
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        let display = NotchDisplay(id: 1, frame: CGRect(x: -20000, y: 0, width: 1470, height: 956))
        let notch = NotchController(services: services, connected: { [display] }) { _ in }
        #expect(services.preferences.isNotchSeen)
        notch.fill([1])
        #expect(!services.preferences.isNotchSeen, "an app fills the only screen")
        notch.fill([])
        #expect(services.preferences.isNotchSeen == notch.isInSight)
        services.preferences.isNotchSeen = true
        notch.closeWhenNobodyIsThere()
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        #expect(!services.preferences.isNotchSeen)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
    }
}

@MainActor @Suite struct PictureTests {
    /// Drawn without the graphics processor, it still has no seam along an edge.
    @Test(arguments: [true, false]) func theSharedPictureIsCompleteUpToTheEdges(isOneMoment: Bool) throws {
        let home = ClockPlace(zone: "Europe/Berlin", city: "Berlin"), them = ClockPlace(zone: "Asia/Tokyo", city: "Tokyo"), start = Date(timeIntervalSince1970: 1_780_000_000)
        let share = ClockShare(home: home, them: them, moment: start, blocks: isOneMoment ? [] : [DateInterval(start: start, duration: 5400)], format: ClockFormat(uses24Hour: true))
        let picture = try #require(ShareCard.png(share).flatMap(NSBitmapImageRep.init))
        #expect(picture.pixelsWide == 1120 && picture.pixelsHigh > 100)
        let edges = (0..<picture.pixelsWide).flatMap { [($0, 0), ($0, picture.pixelsHigh - 1)] } + (0..<picture.pixelsHigh).flatMap { [(0, $0), (picture.pixelsWide - 1, $0)] }
        #expect(edges.allSatisfy { picture.colorAt(x: $0.0, y: $0.1)?.alphaComponent == 1 })
    }
}

@MainActor @Suite struct MemoryTests {
    /// Every look somebody tries makes a picture of a component.
    @Test func settingsTakesItsPicturesAlong() {
        let window = SettingsWindow(services: Services(preferences: Preferences(defaults: nil), isDemo: true), navigation: SettingsNavigation())
        _ = Showroom.picture(.timer, .half, AppearanceOptions())
        #expect(Showroom.isOpen)
        window.close()
        #expect(!Showroom.isOpen)
    }

    /// The live check reads real pictures this way.
    @Test func aPictureIsReadByAProcessThatEnds() async throws {
        let folder = URL.temporaryDirectory.appending(path: "jpy-reader-\(UUID().uuidString)"), helper = folder.appending(path: "helper")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("#!/bin/sh\necho \"{\\\"text\\\":\\\"$1 $2\\\"}\"\n".utf8).write(to: helper)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helper.path)
        #expect(await ClipboardImageReader.readApart(URL(filePath: "/a b.png"), within: .seconds(9), helper: helper) == .init(text: "--read-picture /a b.png"))
        #expect(await ClipboardImageReader.readApart(URL(filePath: "/a.png"), within: .seconds(9), helper: folder.appending(path: "gone")) == .init(), "tried again at the next launch")
    }

    @Test func rowsOfAppsKeepOnlySmallIcons() async throws {
        let source = AppIcons.Source.type(.folder)
        let small = try #require(await AppIcons.load(source, .row)), large = try #require(await AppIcons.load(source, .preview))
        func width(_ icon: NSImage) -> Int? { icon.cgImage(forProposedRect: nil, context: nil, hints: nil)?.width }
        #expect(width(small) == 48)
        #expect(width(large) == 192)
        #expect(AppIcons.cached(source, .row) === small)
    }
}
