import AppKit
import SwiftUI
@testable import JPYKit

/// Component windows and Search. Places and pins stay in memory.
extension Check {
    /// The real presenting, on the displays of this check.
    func makeWindows() -> StandaloneWindows {
        var screen = StandaloneWindows.Screen()
        // Otherwise it looks under the real pointer.
        screen.isClickInApp = { true }
        screen.areas = { [unowned self] in displays.map { $0.frame.insetBy(dx: 0, dy: 40) } }
        screen.main = { [unowned self] in displays.first.map { $0.frame.insetBy(dx: 0, dy: 40) } ?? .zero }
        screen.pointer = { [unowned self] in pointer }
        return StandaloneWindows(services: services, defaults: nil, screen: screen)
    }

    func windows() async {
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        fill()
        services.preferences.values.display = .every
        controller.start()
        pretendKeyboard()
        await wait(1)
        let windows = makeWindows(), changed = { NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp) }

        for activity in ActivityID.allCases {
            pointer = CGPoint(x: Self.laptop.axis, y: 900)
            controller.show(on: laptop, solo: activity)
            windows.show(activity)
            await wait(0.4)
            guard let panel = windows.open[activity]?.panel else { expect("\(activity) opens", false); continue }
            // Not the fade in: macOS draws no steps of it for a window nobody can see.
            expect("\(activity.title) in a window and in the notch", panel.isVisible && isOpen && state.solo == activity
                && displays[0].frame.contains(panel.frame) && panel.frame.size == StandaloneView.size(isTall: false), "\(panel.frame), notch open \(isOpen) on \(String(describing: state.solo))")
            picture("window-\(activity.rawValue)", of: panel)
            windows.close(activity)
            await wait(0.05)
            expect("closing the window leaves the notch", isOpen && !panel.isVisible)
            controller.close()
        }
        await closed()

        guard nobodyTypes else { return print("  skip  the rest of the windows, the screen is not locked") }
        // The shortcut calls this. Registering a real one would take it from the person at the Mac.
        windows.toggle(.clocks)
        await wait(0.3)
        expect("the shortcut opens, with the keyboard", windows.open[.clocks]?.panel.isKeyWindow == true)
        windows.toggle(.clocks)
        expect("and closes", windows.open.isEmpty && !windows.isWatchingClicks)

        windows.show(.clocks)
        await wait(0.3)
        let clocks = windows.open[.clocks]!.panel!
        if let pin = find("Keep open", in: clocks) { await click(pin, in: clocks) }
        expect("the pin works on the first click", windows.open[.clocks]?.isPinned == true)
        windows.clickedElsewhere()
        await escape(in: clocks)
        expect("pinned, it stays through a click elsewhere and Escape", clocks.isVisible)
        await press("w", code: 13, with: .command, in: clocks)
        expect("Command W closes it all the same", !clocks.isVisible && windows.open.isEmpty)
        windows.show(.clocks)
        expect("the pin is remembered", windows.open[.clocks]?.isPinned == true)
        windows.togglePin(.clocks)
        await wait(0.2)
        await escape(in: windows.open[.clocks]!.panel)
        expect("unpinned, Escape closes it", windows.open.isEmpty)
        windows.show(.clocks)
        windows.clickedElsewhere()
        expect("and so does a click elsewhere", windows.open.isEmpty)
        windows.show(.timer)
        await wait(0.3)
        if let close = find("Close", in: windows.open[.timer]!.panel) { await click(close, in: windows.open[.timer]!.panel) }
        expect("the close button works on the first click", windows.open.isEmpty)

        windows.show(.system)
        windows.togglePin(.system)
        let system = windows.open[.system]!.panel!
        pointer = CGPoint(x: system.frame.midX, y: system.frame.maxY - 10)
        windows.drag(.system)
        pointer = CGPoint(x: Self.monitor.frame.midX, y: 700)
        windows.drag(.system)
        windows.drop(.system)
        let moved = system.frame
        displays = [Self.laptop]
        changed()
        await wait(0.2)
        let inside = Self.laptop.frame.contains(system.frame)
        displays = [Self.laptop, Self.monitor]
        changed()
        await wait(0.2)
        expect("a window follows when its display goes, and returns with it", Self.monitor.frame.contains(moved) && inside && system.frame == moved, "\(moved), \(system.frame)")
        windows.close(.system)

        windows.show(.clipboard)
        await wait(0.2)
        windows.open[.clipboard]!.state.tall = .clipboard
        await wait(0.4)
        let history = windows.open[.clipboard]!.panel!
        expect("the clipboard history makes the window taller", history.frame.size == StandaloneView.size(isTall: true))
        await escape(in: history)
        await wait(0.3)
        expect("Escape goes back one step", windows.open[.clipboard] != nil && history.frame.size == StandaloneView.size(isTall: false))
        await escape(in: history)
        expect("and then closes", windows.open.isEmpty)

        await scriptWindow(windows)
        await scriptPrivacy(windows)

        windows.show(.weather)
        await wait(0.3)
        let weather = windows.open[.weather]!.panel!
        if let city = find("Choose weather place, \(services.weather.place.name)", in: weather) { await click(city, in: weather) }
        expect("a click on the city lists the places", services.weather.list == .places)
        await escape(in: weather)
        expect("Escape leaves the list first", services.weather.list == nil && windows.open[.weather] != nil)
        await escape(in: weather)
        expect("then the window", windows.open.isEmpty)

        for (link, activity) in [("jpy://open/clocks", ActivityID.clocks), ("jpy://open/script", nil), ("jpy://open/clocks?x=1", nil), ("jpy://OPEN/clocks", nil)] {
            URL(string: link).flatMap(ActivityID.init(link:)).map { windows.show($0) }
            await wait(0.2)
            expect("\(link) \(activity == nil ? "does nothing" : "opens it") while the notch is closed", Array(windows.open.keys) == [activity].compactMap { $0 } && !isOpen)
            windows.open.keys.forEach(windows.close)
        }

        windows.show(.clocks)
        windows.show(.timer)
        windows.togglePin(.timer)
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
        expect("when the display goes off only the pinned one stays", Array(windows.open.keys) == [.timer])
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.screensDidWakeNotification, object: nil)
        windows.close(.timer)
        await wait(0.3)
        expect("no window left behind", !visible.contains { $0.contains("Standalone") }, "\(visible)")
    }

    /// With a real drag of its header and real clicks. `StandaloneTests` does the same without a visible window, also after a restart.
    private func scriptWindow(_ windows: StandaloneWindows) async {
        services.preferences.values.prompterOptions.hidesFromScreenSharing = true
        windows.show(.prompter)
        await wait(0.3)
        let panel = windows.open[.prompter]!.panel!, start = panel.frame
        let grab = CGPoint(x: start.midX, y: start.maxY - 12)
        for (type, step) in [(NSEvent.EventType.leftMouseDown, 0.0), (.leftMouseDragged, 5), (.leftMouseDragged, 40), (.leftMouseDragged, 80), (.leftMouseUp, 80)] {
            pointer = CGPoint(x: grab.x - step, y: grab.y - step)
            NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: panel.convertPoint(fromScreen: pointer), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
            await wait(0.05)
        }
        let moved = panel.frame
        expect("the script window follows a drag of its header", moved.size == start.size && moved.minX < start.minX - 50 && moved.minY < start.minY - 50, "\(start), \(moved)")
        if let pin = find("Keep open", in: panel) { await click(pin, in: panel) }
        expect("its pin lets go", windows.open[.prompter]?.isPinned == false)
        if let close = find("Close", in: panel) { await click(close, in: panel) }
        expect("it closes", windows.open.isEmpty && !panel.isVisible)
        windows.show(.prompter)
        await wait(0.3)
        let again = windows.open[.prompter]!
        expect("and comes back where it was, unpinned, out of recordings", again.panel.frame == moved && !again.isPinned && !isRecorded(again.panel), "\(again.panel.frame)")
        windows.togglePin(.prompter)
        windows.close(.prompter)
    }

    /// Hiding, showing and hiding again, while somebody types in the script.
    private func scriptPrivacy(_ windows: StandaloneWindows) async {
        func hide(_ hides: Bool) async { services.preferences.values.prompterOptions.hidesFromScreenSharing = hides; await wait(0.3) }
        var panel: StandalonePanel { windows.open[.prompter]!.panel }
        let prompter = services.prompter
        await hide(true)
        windows.show(.prompter)
        // Also after a failure, or the steps that follow find a window too many.
        defer { prompter.isEditing = false; windows.close(.prompter) }
        await wait(0.5)
        prompter.move(by: 3)
        prompter.isEditing = true
        await wait(0.5)
        // A click would wait here for a real mouse button. What counts below is that the focus stays.
        func editor(in view: NSView) -> NSTextView? { view as? NSTextView ?? view.subviews.lazy.compactMap { editor(in: $0) }.first }
        if let text = editor(in: panel.contentView!) { panel.makeFirstResponder(text) }
        let frame = panel.frame, position = prompter.position(at: .now), before = prompter.text.count
        guard let text = panel.firstResponder as? NSTextView else { return expect("the script has the typing focus", false, "\(String(describing: panel.firstResponder))") }
        for round in 1...3 {
            expect("the script window is kept out of recordings, time \(round)", !isRecorded(panel))
            await hide(false)
            expect("and let back in", isRecorded(panel) && panel.isVisible)
            await hide(true)
            expect("in the same place, pinned, with the keyboard, at the same line", panel.frame == frame && windows.open[.prompter]?.isPinned == true
                && panel.isKeyWindow && panel.firstResponder === text && prompter.position(at: .now) == position, "\(panel.frame), \(String(describing: panel.firstResponder))")
            await press("a", code: 0, in: panel)
            expect("and typing goes on", prompter.text.count == before + round, "\(prompter.text.count - before) letters")
        }
        expect("hidden at the end", !isRecorded(panel))
    }

    func search() async {
        fill()
        pretendKeyboard()
        controller.start()
        await wait(1)
        let quick = services.quick
        pointer = CGPoint(x: Self.laptop.axis, y: 800)
        controller.toggle(.quick)
        await wait(0.8)
        picture("launcher")
        var seen = Set([quick.selectedID])
        for code in [124, 125, 123, 126, 125, 125, 125, 125] as [UInt16] {
            await arrow(code)
            seen.insert(quick.selectedID)
        }
        expect("arrows move through the launcher", seen.count >= 4 && quick.selected != nil, "\(seen.count) places")
        for (query, kind) in [("cal", "app"), ("18% of 240", "answer"), ("5 km in miles", "answer"), (":heart", "emoji"), ("zzzzqq", "web")] {
            for letter in query { await press(String(letter), code: 0) }
            await wait(0.1)
            expect("\(query) finds \(kind)", quick.query == query && !quick.items.isEmpty && (quick.items.first?.id == "web") == (kind == "web"), "\(quick.query), \(quick.items.count)")
            picture("search-\(kind)")
            await escape()
            expect("Escape clears it", quick.query.isEmpty && isOpen)
        }
        await press("\r", code: 36)
        await wait(0.2)
        expect("Return runs it and closes", !isOpen)
        await closed()

        // Its own Search with everything it could do to the Mac written down instead.
        var done: [String] = []
        let windows = makeWindows()
        let effects = QuickEffects(exists: { _ in true }, isRisky: { _ in false }, openApp: { done.append("app " + $0) }, showInFinder: { done.append("finder " + $0) },
                                   open: { done.append("open \($0)") }, lockScreen: { done.append("lock"); return true }, clipboard: { nil }, copy: { done.append("copy " + $0) })
        struct NoFiles: FileFinder { func files(named words: [String], opened: Bool) async -> [FileEntry] { [] } }
        let own = QuickModel(preferences: services.preferences, folder: folder.appending(path: "home/search"), effects: effects, finder: NoFiles())
        own.setApps([AppEntry(name: "Mail", path: "/System/Applications/Mail.app", version: "16.0")])
        own.perform = { command in if case .open(let activity, .window) = command { windows.show(activity) } else { done.append(command.id) } }
        let panel = StandalonePanel(title: "Search", content: QuickView(model: own, paster: Paster(preferences: services.preferences, dismiss: { done.append("closed") })))
        panel.setFrame(CGRect(x: -19500, y: 300, width: 612, height: 372), display: false)
        panel.orderFrontRegardless()
        await wait(0.5)
        own.query = "mail"
        await press("\r", code: 36, in: panel)
        expect("Return opens the app, after closing", done == ["closed", "app /System/Applications/Mail.app"], "\(done)")
        done = []
        own.query = "mail"
        await press("\r", code: 36, with: .command, in: panel)
        expect("Command Return shows it in Finder", done.contains { $0.hasPrefix("finder") }, "\(done)")
        done = []
        own.query = "clocks"
        await wait(0.1)
        await press("1", code: 18, with: .command, in: panel)
        await wait(0.3)
        expect("Command 1 opens a component that is in no page as a window", windows.open[.clocks]?.panel.isVisible == true, "\(done), \(own.items.map(\.id))")
        windows.open.keys.forEach(windows.close)
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func arrow(_ code: UInt16) async {
        let characters: [UInt16: Int] = [123: NSLeftArrowFunctionKey, 124: NSRightArrowFunctionKey, 125: NSDownArrowFunctionKey, 126: NSUpArrowFunctionKey]
        await press(String(UnicodeScalar(characters[code]!)!), code: code, with: [.function, .numericPad])
    }
}
