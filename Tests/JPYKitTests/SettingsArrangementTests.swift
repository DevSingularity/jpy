import AppKit
import SwiftUI
import Testing
@testable import JPYKit

struct SettingsArrangementTests {
    private let first = Page(left: .calendar, right: .weather), second = Page(left: .timer, right: nil)

    private var values: PreferenceValues {
        var values = PreferenceValues()
        values.pages = [first, second]
        values.pinned = [.shelf]
        values.compactOrder = [.timer, .calendar]
        return values
    }

    private func sides(_ values: PreferenceValues) -> [[ActivityID]] { values.pages.map { [$0.left, $0.right].compactMap { $0 } } }

    private func dropping(_ item: BoardItem, at spot: BoardSpot, in start: PreferenceValues? = nil) -> PreferenceValues {
        var result = start ?? values
        result.drop(item, at: spot)
        return result
    }

    @Test func aComponentFromTheTrayTakesAHalf() {
        #expect(sides(dropping(.component(.notes, from: .tray), at: .half(first.id, .left))) == [[.notes, .weather], [.timer]])
        #expect(sides(dropping(.component(.notes, from: .tray), at: .half(second.id, .left))) == [[.calendar, .weather], [.notes, .timer]])
        #expect(sides(dropping(.component(.notes, from: .tray), at: .half(second.id, .right))) == [[.calendar, .weather], [.timer, .notes]])
    }

    @Test func componentsOnPagesTradePlaces() {
        #expect(sides(dropping(.component(.timer, from: nil), at: .half(first.id, .left))) == [[.timer, .weather], [.calendar]])
        #expect(sides(dropping(.component(.weather, from: nil), at: .half(first.id, .left))) == [[.weather, .calendar], [.timer]])
        #expect(sides(dropping(.component(.weather, from: nil), at: .half(second.id, .right))) == [[.calendar], [.timer, .weather]])
    }

    @Test func aNewPageTakesAComponentOffItsOldOne() {
        #expect(sides(dropping(.component(.weather, from: nil), at: .newPage)) == [[.calendar], [.timer], [.weather]])
        #expect(!values.accepts(.component(.timer, from: nil), at: .newPage))
    }

    @Test func pagesMoveAndLeave() {
        #expect(sides(dropping(.page(second.id), at: .half(first.id, .left))) == [[.timer], [.calendar, .weather]])
        #expect(sides(dropping(.page(first.id), at: .newPage)) == [[.timer], [.calendar, .weather]])
        let one = dropping(.page(second.id), at: .tray)
        #expect(sides(one) == [[.calendar, .weather]])
        #expect(sides(dropping(.page(first.id), at: .tray, in: one)) == [[.calendar, .weather]])
    }

    @Test func theTrayTakesThingsOnlyFromWhereTheyWerePickedUp() {
        let offPage = dropping(.component(.timer, from: .half(second.id, .left)), at: .tray)
        #expect(sides(offPage) == [[.calendar, .weather]])
        #expect(offPage.compactOrder == [.timer, .calendar])
        #expect(dropping(.component(.timer, from: .closed(0)), at: .tray).compactOrder == [.calendar])
        #expect(dropping(.component(.shelf, from: .header(0)), at: .tray).pinned.isEmpty)
    }

    @Test func headerAndClosedNotchKeepTheirLimits() {
        var full = values
        full.pinned = [.shelf, .mirror, .tools, .notes]
        full.compactOrder = [.timer, .calendar, .weather]
        #expect(dropping(.component(.clipboard, from: .tray), at: .header(1), in: full).pinned == [.shelf, .clipboard, .tools, .notes])
        #expect(dropping(.component(.notes, from: .header(3)), at: .header(0), in: full).pinned == [.notes, .shelf, .mirror, .tools])
        #expect(dropping(.component(.tasks, from: .tray), at: .closed(2), in: full).compactOrder == [.timer, .calendar, .tasks])
        #expect(!values.accepts(.component(.notes, from: .tray), at: .closed(0)))
    }

    /// Whatever people do, no component shows twice and no limit breaks.
    @Test func everySequenceOfDropsKeepsTheNotchValid() {
        var random = Seeded(state: 7), values = values
        for _ in 0..<4000 {
            let spots = values.pages.flatMap { [BoardSpot.half($0.id, .left), .half($0.id, .right)] } + [.newPage, .tray] + (0..<4).map(BoardSpot.header) + (0..<3).map(BoardSpot.closed)
            let items = ActivityID.allCases.map { BoardItem.component($0, from: spots.randomElement(using: &random)) } + values.pages.map { .page($0.id) }
            values.drop(items.randomElement(using: &random)!, at: spots.randomElement(using: &random)!)
            let shown = values.pages.flatMap { [$0.left, $0.right].compactMap { $0 } }
            #expect(Set(shown).count == shown.count && (1...PreferenceValues.pageLimit).contains(values.pages.count))
            #expect(Set(values.pages.map(\.id)).count == values.pages.count)
            #expect(Set(values.pinned).count == values.pinned.count && values.pinned.count <= PreferenceValues.headerLimit)
            #expect(Set(values.compactOrder).count == values.compactOrder.count && values.compactOrder.count <= PreferenceValues.closedLimit)
        }
    }

    @Test func menusSwapAndWiden() {
        var values = values
        values.swapHalves(first.id)
        #expect(sides(values).first == [.weather, .calendar])
        values.useWholePage(first.id, for: .right)
        #expect(sides(values).first == [.calendar])
        values.shiftPage(first.id, by: 1)
        #expect(sides(values) == [[.timer], [.calendar]])
        values.shiftPage(first.id, by: 1)
        #expect(sides(values) == [[.timer], [.calendar]])
    }

    /// The same path a mouse takes, without one: AppKit hands the drag to the picture.
    @MainActor @Test func theBoardTakesItsOwnDragsOnly() async throws {
        let preferences = Preferences(defaults: nil)
        preferences.values.pages = [first, second]
        let host = NSHostingView(rootView: PagesView(preferences: preferences, navigation: SettingsNavigation(), dragged: .component(.notes, from: .tray)))
        let window = offscreen(host, CGSize(width: 560, height: 700))
        try await eventually("The board listens for drags") { !targets(in: host).isEmpty }

        func drop(_ type: NSPasteboard.PasteboardType) -> Bool {
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            pasteboard.setData(Data([1]), forType: type)
            for y in stride(from: 660, to: 200, by: -20) {
                let drag = FakeDrag(pasteboard: pasteboard, location: CGPoint(x: 150, y: y), window: window)
                for view in targets(in: host) where view.convert(view.bounds, to: nil).contains(drag.draggingLocation) && view.draggingEntered(drag) == .move && view.prepareForDragOperation(drag) && view.performDragOperation(drag) { return true }
            }
            return false
        }
        #expect(!drop(.string))
        #expect(preferences.values.pages == [first, second])
        #expect(drop(.init(BoardDrag.type.identifier)))
        try await eventually("Notes landed on a page") { preferences.values.isOnPage(.notes) }
    }

    @MainActor private func targets(in view: NSView) -> [NSView] {
        (view.registeredDraggedTypes.isEmpty ? [] : [view]) + view.subviews.flatMap(targets)
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        let mixed = (state ^ (state >> 30)) &* 0xBF58_476D_1CE4_E5B9
        return mixed ^ (mixed >> 27)
    }
}

/// Never shown.
@MainActor func offscreen(_ view: NSView, _ size: CGSize) -> NSWindow {
    TestWindows.refusesOtherProcesses
    let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = view
    view.frame = CGRect(origin: .zero, size: size)
    view.layoutSubtreeIfNeeded()
    return window
}

@MainActor final class FakeDrag: NSObject, @preconcurrency NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingLocation: NSPoint
    let draggingDestinationWindow: NSWindow?
    init(pasteboard: NSPasteboard, location: NSPoint, window: NSWindow) { (draggingPasteboard, draggingLocation, draggingDestinationWindow) = (pasteboard, location, window) }

    let draggingSourceOperationMask: NSDragOperation = [.move, .copy, .generic]
    var draggedImageLocation: NSPoint { draggingLocation }
    let draggedImage: NSImage? = nil
    let draggingSource: Any? = nil
    let draggingSequenceNumber = 1
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    let springLoadingHighlight = NSSpringLoadingHighlight.none
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
}
