extension Services {
    /// Does what was typed in Search. Returns false when its component should be shown to finish the job.
    func perform(_ action: QuickAction) -> Bool {
        switch action {
        // With no room left the tile shows, where one can be stopped.
        case .timer(let seconds, let name, _): return timer.addTimer(seconds, name: name)
        case .focus(let minutes, let name):
            timer.startFocus(minutes: minutes, on: name)
            return true
        case .timersFull: return false
        case .stopTimer, .stopAll:
            timer.stopAll()
            return true
        case .stopOne(let one):
            timer.stop(one.place)
            return true
        case .task(let text):
            // The tile shows whether the service took it.
            tasks.add(text)
            return false
        case .eventDraft(let text):
            // Filled in for the person to check. One that is on its way is left alone.
            guard calendar.draft?.isSaving != true else { return false }
            calendar.select(calendar.now)
            calendar.draft = CalendarModel.Draft(text: text)
            return false
        case .note(let text): return notes.append(text)
        case .event(let text, _):
            // Showing the tile picks today, so this comes after. It ends on the day of the event.
            let add = { [calendar] in calendar.add(text) }
            if isShown(.calendar) { add() } else { onAppear[.calendar] = add }
            return false
        case .awake(let span):
            tools.awake.turnOn(span)
            return true
        case .awakeUntil(let end):
            tools.awake.turnOn(until: end)
            return true
        }
    }
}
