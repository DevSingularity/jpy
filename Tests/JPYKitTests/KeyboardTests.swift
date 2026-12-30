import SwiftUI
import Testing
@testable import JPYKit

/// Without this setting of macOS, Tab only stops at text and at our own dials.
@MainActor private let reachesButtons: Bool = { _ = NSApplication.shared; return NSApp.isFullKeyboardAccessEnabled }()

@MainActor @Suite struct KeyboardTests {
    @Test func arrowsMoveThroughAGrid() {
        #expect(ArrowStep.index(from: 1, by: .downArrow, count: 6, columns: 3) == 4)
        #expect(ArrowStep.index(from: 4, by: .downArrow, count: 6, columns: 3) == 4, "The last row holds.")
        #expect(ArrowStep.index(from: 1, by: .leftArrow, count: 6, columns: 3) == 0)
        #expect(ArrowStep.index(from: 1, by: .leftArrow, count: 6, columns: 3, isRightToLeft: true) == 2)
        #expect(ArrowStep.index(from: 1, by: .leftArrow, count: 6) == nil, "A list leaves the sideways arrows alone.")
        #expect(ArrowStep.index(from: 1, by: .space, count: 6, columns: 3) == nil)
    }

    /// Clipboard is left to its owner.
    private static let screens = Screen.inPanel.filter { !["search", "clipboard", "clipboard, half", "clipboard history"].contains($0.name) }

    @Test(.enabled(if: reachesButtons), arguments: screens) func tabReachesEveryButton(_ screen: Screen) {
        let walk = KeyboardWalk(screen.view(), size: screen.size)
        defer { walk.close() }
        // The keyboard chooses files with the arrows and Command A, not one button at a time.
        let buttons = Set(walk.items.filter { $0.role == "AXButton" && $0.isEnabled && !$0.actions.contains("Remove from shelf") && $0.hint != "Selects everything" }.map(\.label))
        let missed = buttons.subtracting(walk.stops().map(\.label))
        #expect(missed.isEmpty)
    }

    @Test(.enabled(if: reachesButtons), arguments: ActivityID.allCases) func tabFinishesOneTileBeforeTheNext(_ activity: ActivityID) {
        let screen = Screen.half(activity), walk = KeyboardWalk(screen.view(), size: screen.size)
        defer { walk.close() }
        // Starting in the left tile, it goes right, and only then round to the header.
        let columns = walk.stops().prefix { $0.frame.minY > 36 }.map { $0.frame.midX > screen.size.width / 2 }
        #expect(columns == columns.filter { !$0 } + columns.filter { $0 })
    }

    @Test(.enabled(if: reachesButtons)) func startsInTheTile() {
        let walk = open(.calendar)
        defer { walk.close() }
        #expect(walk.focus?.label == "March")
    }

    @Test(.enabled(if: reachesButtons)) func arrowsWalkLists() {
        var services: Services!
        let dates = open(.countdown) { services = $0 }
        defer { dates.close() }
        tab(dates, to: "Version 2 launch")
        dates.press(.down)
        #expect(dates.focus?.label.hasPrefix("Maya's birthday") == true)
        dates.press(.delete)
        #expect(services.countdown.deleted?.item.title == "Maya's birthday")
        #expect(dates.focus?.label.hasPrefix("Morning runs") == true, "The focus moves on instead of getting lost.")

        let tasks = open(.tasks)
        defer { tasks.close() }
        tab(tasks, to: "Complete Renew passport")
        tasks.press(.down)
        #expect(tasks.focus?.label == "Complete Fix sync after wake")

        let windows = open(.windows)
        defer { windows.close() }
        tab(windows, to: "Left half")
        windows.press(.down)
        #expect(windows.focus?.label == "Top left")
        windows.press(.right)
        #expect(windows.focus?.label == "Top right")
    }

    @Test(.enabled(if: reachesButtons)) func arrowsChooseADay() {
        var services: Services!
        let walk = open(.calendar) { services = $0 }
        defer { walk.close() }
        let day = services.calendar.selectedDay
        tab(walk, to: "Wednesday")
        walk.press(.right)
        #expect(services.calendar.selectedDay == DayStrip.shift(day, by: 1, calendar: services.calendar.calendar))
        #expect(walk.focus?.label.hasPrefix("Thursday") == true)
    }

    @Test(.enabled(if: reachesButtons)) func aMonthStartsOnTheChosenDay() {
        var services: Services!
        let walk = open(.calendar) { services = $0 }
        defer { walk.close() }
        tab(walk, to: "March")
        walk.press(.space)
        #expect(services.calendar.month != nil)
        walk.press(.down)
        #expect(walk.focus?.label.contains("18") == true)
        #expect(services.escape() && services.calendar.month == nil && !services.escape())
    }

    @Test(.enabled(if: reachesButtons)) func anEventOpensOnItsWayBack() {
        var services: Services!
        let walk = open(.calendar) { services = $0 }
        defer { walk.close() }
        tab(walk, to: "Design review")
        walk.press(.space)
        #expect(services.calendar.opened != nil && walk.focus?.label == "Back to the day")
        #expect(services.escape() && services.calendar.opened == nil && !services.escape())
    }

    @Test func arrowsChooseAFile() {
        let shelf = ShelfModel(store: nil)
        shelf.loadDemo()
        shelf.selectNext(by: .rightArrow, columns: 3)
        #expect(shelf.selected == shelf.items[0])
        shelf.selectNext(by: .downArrow, columns: 3)
        #expect(shelf.selected == shelf.items[3])
        #expect(ShelfGrid.columns(in: Theme.fullWidth) == 6 && ShelfGrid.columns(in: Theme.halfWidth) == 3)
    }

    @Test(.enabled(if: reachesButtons)) func textIsNoTrap() {
        let walk = open(.notes)
        defer { walk.close() }
        tab(walk, to: "Ideas for the talk")
        walk.press(.tab)
        walk.press(.tab, .control)
        #expect(walk.focus?.label == "Turn lines into a checklist")
    }

    @Test func escapeGoesOneStepBack() {
        let services = Screen.demoServices()
        services.calendar.draft = .init()
        services.clocks.beginAdding()
        services.tasks.isAdding = true
        services.state.solo = .notes
        #expect(!services.escape(), "Nothing on another page takes the key.")
        for activity in [ActivityID.calendar, .clocks, .tasks] {
            services.state.solo = activity
            #expect(services.escape())
            #expect(!services.escape())
        }
        #expect(services.calendar.draft == nil && !services.clocks.isAdding && !services.tasks.isAdding)
    }

    @Test func theClosedNotchSpeaksInFull() {
        let services = Screen.demoServices()
        #expect(services.timer.compact?.spokenText == "18 minutes, 24 seconds left")
        #expect(services.tasks.compact?.spokenText == "7 tasks left today")
        #expect(services.calendar.compact?.spokenText == "Design review, in 5 minutes")
    }

    private func open(_ activity: ActivityID, _ change: @escaping @MainActor (Services) -> Void = { _ in }) -> KeyboardWalk {
        let screen = Screen.panel(activity.rawValue) { $0.state.solo = activity; change($0) }
        return KeyboardWalk(screen.view(), size: screen.size)
    }

    private func tab(_ walk: KeyboardWalk, to label: String) {
        for _ in 0..<40 where walk.focus?.label.hasPrefix(label) != true { walk.press(.tab) }
    }
}
