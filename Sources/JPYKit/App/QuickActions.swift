extension Services {
    /// Does what was typed in Search. Returns false when its component should be shown to finish the job.
    func perform(_ action: QuickAction) -> Bool {
        switch action {
        case .timer(let seconds):
            // The length can only change while the timer is idle.
            timer.cancelTimer()
            timer.mode = .timer
            timer.setDuration(seconds)
            timer.startTimer()
            return true
        case .stopTimer:
            timer.cancelTimer()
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
        case .note(let text):
            guard notes.loadState == .loaded else { return false }
            notes.text += (notes.text.isEmpty || notes.text.hasSuffix("\n") ? "" : "\n") + text
            notes.flush()
            return !notes.text.isEmpty && notes.saveError == nil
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
