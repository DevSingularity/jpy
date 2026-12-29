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
        case .focus:
            timer.startFocus()
            return true
        case .task(let text):
            // The tile shows whether the service took it.
            tasks.entryText = text
            tasks.add()
            return false
        case .note(let text):
            guard notes.loadState == .loaded else { return false }
            notes.text += (notes.text.isEmpty || notes.text.hasSuffix("\n") ? "" : "\n") + text
            notes.flush()
            return !notes.text.isEmpty && notes.saveError == nil
        case .awake(let span):
            tools.awake.turnOn(span)
            return true
        }
    }
}
