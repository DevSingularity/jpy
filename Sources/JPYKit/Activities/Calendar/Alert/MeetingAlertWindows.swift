import AppKit
import SwiftUI

/// Puts the large alert on every display while the calendar has one, and takes it away while others may see it.
@MainActor @Observable
final class MeetingAlertWindows {
    /// nil while nothing is on screen.
    private(set) var card: MeetingAlertCard?
    @ObservationIgnored private(set) var panels: [(display: NotchDisplay, panel: NSPanel)] = []

    @ObservationIgnored private let calendar: CalendarModel
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let displays: @MainActor () -> [NotchDisplay]
    @ObservationIgnored private let audience: @MainActor ([CGDirectDisplayID]) -> DisplayUse.Audience
    @ObservationIgnored private let escapeKey: EscapeKey
    @ObservationIgnored private let bring: @MainActor (NSPanel) -> Void
    @ObservationIgnored private var watch: ChoiceWatch<[CalendarEvent]>?
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?

    init(calendar: CalendarModel, preferences: Preferences, displays: @escaping @MainActor () -> [NotchDisplay] = { NotchDisplay.connected().showing(.every) },
         audience: @escaping @MainActor ([CGDirectDisplayID]) -> DisplayUse.Audience = DisplayUse.audience, escapeKey: EscapeKey = EscapeKey(),
         bring: @escaping @MainActor (NSPanel) -> Void = { $0.orderFrontRegardless() }) {
        (self.calendar, self.preferences, self.displays, self.audience, self.escapeKey, self.bring) = (calendar, preferences, displays, audience, escapeKey, bring)
        escapeKey.press = { [weak self] in self?.dismiss() }
    }

    func start() {
        watch = ChoiceWatch { [calendar] in calendar.alert.events } onChange: { [weak self] _ in self?.look() }
    }

    var isLooking: Bool { looking != nil }

    /// Nothing announces that a recording begins or a display comes, so it looks every second, only for the minutes an alert lasts.
    func look() {
        calendar.updateAlert()
        let events = calendar.alert.events
        guard !events.isEmpty else {
            looking?.cancel()
            looking = nil
            return takeAway()
        }
        if looking == nil {
            looking = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { self?.look() }
                    if self == nil { return }
                }
            }
        }
        let displays = displays(), audience = audience(displays.map(\.id))
        guard audience != .others, !displays.isEmpty else { return takeAway() }
        let new = MeetingAlertCard(events: events, now: calendar.now, showsDetails: audience == .nobody)
        let isNews = new?.title != card?.title || new?.lines.map(\.id) != card?.lines.map(\.id)
        if card != new { card = new }
        if panels.map(\.display) != displays { cover(displays) }
        if isNews, let new { AccessibilityNotification.Announcement("\(new.spoken). Press Escape to dismiss.").post() }
        // The open notch may have the key. Then the first press closes that.
        if settling == nil { escapeKey.take(true) }
    }

    func dismiss() {
        calendar.dismissAlert()
        look()
    }

    private func cover(_ displays: [NotchDisplay]) {
        let isNew = panels.isEmpty
        panels.forEach { $0.panel.orderOut(nil) }
        panels = displays.map { ($0, MeetingAlertPanel(frame: $0.frame, content: MeetingAlertScreen(windows: self, calendar: calendar, preferences: preferences, isStill: !isNew))) }
        panels.forEach { bring($0.panel) }
        guard isNew else { return panels.forEach { $0.panel.ignoresMouseEvents = false } }
        // A click or Escape on its way when the card comes was meant for the app in front.
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    /// From here on the card takes clicks and Escape, and nothing else.
    func settle() {
        settling?.cancel()
        settling = nil
        guard !panels.isEmpty else { return }
        panels.forEach { $0.panel.ignoresMouseEvents = false }
        escapeKey.take(true)
    }

    private func takeAway() {
        settling?.cancel()
        settling = nil
        escapeKey.take(false)
        panels.forEach { $0.panel.orderOut(nil) }
        panels = []
        if card != nil { card = nil }
    }

    fileprivate var actions: MeetingAlertView.Actions {
        MeetingAlertView.Actions(join: { [weak self] in self?.calendar.join($0); self?.look() },
                                 snooze: { [weak self] in self?.calendar.snoozeAlert(untilTheStart: $0); self?.look() },
                                 dismiss: { [weak self] in self?.dismiss() })
    }
}

private struct MeetingAlertScreen: View {
    let windows: MeetingAlertWindows
    let calendar: CalendarModel
    let preferences: Preferences
    let isStill: Bool

    var body: some View {
        if let card = windows.card {
            MeetingAlertView(card: card, canWaitForTheStart: calendar.alert.canWaitForTheStart(at: calendar.now), actions: windows.actions, isStill: isStill)
                .environment(\.component, .calendar)
                .appearance(preferences.values.appearanceOptions, hasCamera: false)
        }
    }
}

/// Lies over everything and never takes the keyboard. Recordings leave it out, for the second before it is taken away.
final class MeetingAlertPanel: NSPanel {
    init(frame: CGRect, content: some View) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Event alert"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        sharingType = .none
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        appearance = NSAppearance(named: .darkAqua)
        let host = ClickHost(rootView: content)
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    private final class ClickHost<Content: View>: NSHostingView<Content> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}
