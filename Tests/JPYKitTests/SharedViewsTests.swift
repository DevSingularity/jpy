import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// One model on screen twice: in the notch and in a window. Windows are made but never shown.
@MainActor @Suite struct SharedViewsTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-shared-\(UUID())")

    private func textView(in view: NSView?) -> NoteTextView? {
        view.flatMap { $0 as? NoteTextView ?? $0.subviews.lazy.compactMap(textView).first }
    }

    private func panel(_ view: some View) -> StandalonePanel {
        TestWindows.refusesOtherProcesses
        let panel = StandalonePanel(title: "Test", content: view)
        panel.setFrame(CGRect(x: -5000, y: -5000, width: 640, height: 300), display: false)
        settle(panel)
        return panel
    }

    private func settle(_ panel: NSPanel) {
        panel.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    /// Undoing used to reach past the end of the new text, which ends the app.
    @Test func undoSurvivesAChangeFromTheOtherView() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = NotesModel(directory: folder, notificationCenter: NotificationCenter())
        model.start()
        let panels = (0..<2).map { _ in panel(NotesView(model: model, state: NotchState(), size: .full)) }
        let first = try #require(textView(in: panels[0].contentView)), second = try #require(textView(in: panels[1].contentView))
        for (panel, view) in zip(panels, [first, second]) { panel.makeFirstResponder(view) }
        first.insertText("a longer line of text", replacementRange: first.selectedRange())
        panels.forEach(settle)
        #expect(second.string == "a longer line of text" && first.undoManager?.canUndo == true)
        second.insertText("short", replacementRange: NSRange(location: 0, length: (second.string as NSString).length))
        panels.forEach(settle)
        #expect(first.string == "short")
        first.undoManager?.undo()
        #expect(first.string == "short" && model.text == "short")
        second.undoManager?.undo()
        panels.forEach(settle)
        #expect(model.text == "a longer line of text" && first.string == model.text, "Undo still works where it was typed")
    }

    @Test func aClosedWindowGivesUpItsHoldOnTheShelf() {
        let actions = ShelfModel(store: nil).actions
        autoreleasepool {
            let window = NotchState()
            actions.state = window
            actions.hold(.preview)
            #expect(window.holds == 1)
        }
        let notch = NotchState()
        actions.state = notch
        actions.hold(.preview)
        actions.hold(.preview)
        #expect(notch.holds == 1, "Otherwise the notch closes under its preview")
        actions.release(.preview)
        #expect(notch.holds == 0)
    }

    @Test func openingTheHistoryTwiceKeepsWhatIsBeingTyped() {
        let model = ClipboardModel(preferences: Preferences(defaults: nil), folder: folder, pasteboard: .withUniqueName(), playSound: {})
        model.loadDemo()
        model.browserOpened()
        model.finder.show(.name, for: model.items[0], draft: "")
        model.finder.draft = "half a name"
        model.browserOpened()
        model.browserClosed()
        #expect(model.finder.pane == .name && model.finder.draft == "half a name")
        model.browserClosed()
        #expect(model.finder.pane == .preview && model.finder.draft.isEmpty)

        model.finder.query = "left over"
        model.browserOpened()
        #expect(model.finder.query.isEmpty, "A new visit starts blank")
    }

    @Test func anotherSetupDoesNotSilenceATimer() async throws {
        let preferences = Preferences(defaults: nil)
        (preferences.values.pages, preferences.values.pinned, preferences.values.compactOrder) = ([], [.timer], [])
        (preferences.values.clipboardShortcut, preferences.values.timerSound) = (nil, false)
        let services = Services(preferences: preferences)
        defer {
            services.timer.stop()
            for key in [TimerModel.storageKey, TimerModel.focusKey] { UserDefaults.standard.removeObject(forKey: key) }
        }
        services.syncRunning()
        services.timer.cancelTimer()
        services.timer.setDuration(1)
        services.timer.startTimer()
        preferences.values.pinned = []
        services.syncRunning()
        #expect(services.timer.countdown.isRunning)
        try await eventually("the timer ends") { !services.timer.countdown.isRunning }
    }
}
