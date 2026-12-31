import SwiftUI

extension Services {
    /// `reveal` puts a component on screen and leaves the keyboard where it is.
    func run(_ action: GlobalAction, reveal: (ActivityID) -> Void) async {
        switch action {
        case .join:
            guard let events = await calendar.soonEvents() else { return reveal(.calendar) }
            guard let call = NextEvent.callToJoin(in: events, at: Date()) else { return notice("No call soon", action) }
            calendar.join(call)
        case .microphone:
            switch tools.microphone.toggle() {
            case .ready(_, let isMuted): notice(isMuted ? "Mic muted" : "Mic on", action, symbol: isMuted ? "mic.slash.fill" : "mic.fill", tint: isMuted ? Theme.red : Theme.green)
            case .fixed: notice("Mic cannot mute", action)
            case .none: notice("No microphone", action, symbol: "mic.slash.fill")
            }
        case .script:
            let isShown = isShown(.prompter), play = { [self] in prompter.toggle(holding: standalone.open[.prompter]?.state ?? state) }
            if !isShown { onAppear[.prompter] = play }
            reveal(.prompter)
            if isShown { play() }
        case .focus:
            visit(.timer)
            if timer.countdown.session != nil, timer.countdown.isUnderway {
                timer.stop(.main)
                leave(.timer)
                notice("Focus stopped", action)
            } else {
                timer.startFocus()
                notice("Focus, \(timer.focusMinutes) min", action, name: timer.countdown.name)
            }
        case .darkMode: say(tools.darkMode.toggle(), .darkMode, action)
        case .today: showNotes { $0.openToday() }
        case .desktopIcons: say(tools.desktopIcons.toggle(), .desktopIcons, action)
        case .speedTest:
            visit(.system)
            system.speed.isShown = true
            system.speed.start()
            reveal(.system)
        case .lockKeyboard:
            tools.keyboard.lock()
            // Tools says why it did not work.
            guard tools.keyboard.isLocked else { return reveal(.tools) }
            AccessibilityNotification.Announcement("Keyboard locked for a minute. Click Unlock beside the camera to end it.").post()
        }
    }

    func keyboardUnlocked() {
        notice("Keyboard unlocked", .lockKeyboard, symbol: "lock.open.fill")
        leave(.tools)
    }

    private func say(_ isOn: Bool?, _ labels: SwitchLabels, _ action: GlobalAction) {
        notice(isOn == nil ? "\(labels.title) not available" : "\(labels.title) \(labels.state(isOn).lowercased())", action)
    }

    func announceTimerEnd() { notice(timer.ended == .main && timer.countdown.session?.isFocus == true ? "Focus over" : "Time is up", .focus, symbol: "bell.fill", name: timer.endedName) }

    /// A round on a task, without leaving the list.
    func focus(on name: String) {
        visit(.timer)
        timer.startFocus(minutes: nil, on: name)
    }

    private func notice(_ text: String, _ action: GlobalAction, symbol: String? = nil, tint: Color? = nil, name: String? = nil) {
        hud.show(HUDEvent(kind: .limit, symbol: symbol ?? action.symbol, tint: tint ?? action.activity.tint, level: nil, text: text, leading: name.map { NextEvent.short($0) }), for: 2)
        AccessibilityNotification.Announcement([name, text].compactMap { $0 }.joined(separator: ", ")).post()
    }

    func wireAgenda() {
        quick.timers = { [timer] in QuickTimers(listed: timer.listed, hasRoom: timer.hasRoom) }
        guard !isDemo else { return }
        quick.notes.load = { [notes] in await notes.pages() }
        quick.notes.open = { [weak self] hit in self?.showNotes { $0.open(hit.url, at: hit.place) } }
        clocks.busy = { [calendar] in await calendar.busyTimes(in: $0) }
        quick.agendaSource = QuickAgendaSource(
            load: { [calendar, tasks] in
                async let events = calendar.soonEvents(), items = tasks.knownItems()
                return await QuickAgenda(events: events ?? [], tasks: items)
            },
            join: { [calendar] in calendar.join($0) }, show: { CalendarLinks.open($0) }, open: { TaskLinks.open($0) })
        quick.devices = QuickDevices(away: { [devices] in await devices.lookForAway() }, connect: { [devices] in await devices.connect($0) })
    }
}
