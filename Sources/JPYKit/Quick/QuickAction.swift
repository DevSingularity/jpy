import Foundation

/// Something a component does with what was typed: "timer 10", "task call Sam tomorrow", "note buy milk".
enum QuickAction: Equatable {
    /// In seconds, beside so many others.
    case timer(Int, name: String? = nil, beside: Int = 0)
    /// nil is the length set in Timer, and a round without a name.
    case focus(minutes: Int?, on: String?)
    /// There are as many as jpy keeps, so this only shows them.
    case timersFull
    case stopTimer
    /// With several running, each is offered by its name, and then all of them.
    case stopOne(ListedTimer)
    case stopAll(Int)
    /// Dates in the text are read by Tasks.
    case task(String)
    case note(String)
    /// What was typed, and how it was understood.
    case event(String, NewEvent)
    /// Taken from a copy, so it is only filled in for the person to check.
    case eventDraft(String)
    /// nil keeps the Mac awake until turned off.
    case awake(KeepAwake.Span)
    case awakeUntil(Date)

    var activity: ActivityID {
        switch self {
        case .timer, .focus, .timersFull, .stopTimer, .stopOne, .stopAll: .timer
        case .task: .tasks
        case .note: .notes
        case .event, .eventDraft: .calendar
        case .awake, .awakeUntil: .tools
        }
    }

    var title: String {
        switch self {
        case .timer(let seconds, let name, let others):
            "Start \(others == 0 ? "a" : "another") timer" + (name.map { " “\($0)”" } ?? "") + " for \(Self.length(seconds))"
        case .focus(let minutes, let name):
            "Focus" + (name.map { " on “\($0)”" } ?? "") + (minutes.map { " for \(Self.length($0 * 60))" } ?? "")
        case .stopTimer: "Stop the timer"
        case .timersFull: "Start another timer"
        case .stopOne(let timer): "Stop \(timer.title)"
        case .stopAll(let count): "Stop all \(count) timers"
        case .task(let text): "Add “\(text)” as a task"
        case .note(let text): "Add “\(text)” as a note"
        case .event(_, let event): "Add “\(event.title)” to Calendar"
        case .eventDraft(let text): "Add “\(text)” as an event"
        case .awake(.endless): "Keep this Mac awake"
        case .awake(let span): "Keep this Mac awake for \(span.spoken)"
        case .awakeUntil(let end): "Keep this Mac awake until \(KeepAwake.time(end))\(Calendar.current.isDateInToday(end) ? "" : " tomorrow")"
        }
    }

    var summary: String {
        switch self {
        case .timer(_, _, 0): "Counts down beside the camera."
        case .timer(_, _, let others):
            "Runs beside the \(others == 1 ? "timer" : "\(others) timers") you have. The one that ends next shows beside the camera."
        case .focus: "A focus round, with a break after it. Timers you started go on."
        case .stopTimer: "Clears the timer that is running."
        case .timersFull: "jpy keeps \(TimerModel.limit) at once. Return shows them, so you can stop one first."
        case .stopOne(let timer): "\(timer.left). The others go on."
        case .stopAll: "Clears every timer that is running or paused."
        case .task: "For today, unless you type a date such as tomorrow at 5pm."
        case .note: "Goes at the end of the note you have open."
        case .event(_, let event): Self.when(event)
        case .eventDraft: "Opens Calendar with it filled in. Nothing is saved until you press Return there."
        case .awake(.endless): "Until you turn it off in Tools."
        case .awake, .awakeUntil: "Then it sleeps as usual."
        }
    }

    var verb: String {
        switch self {
        case .timer, .focus: "Start"
        case .timersFull: "Show timers"
        case .stopTimer, .stopOne, .stopAll: "Stop"
        case .task, .note, .event: "Add"
        case .eventDraft: "Fill in"
        case .awake, .awakeUntil: "Keep awake"
        }
    }

    static func parse(_ text: String, now: Date = .now) -> QuickAction? {
        let text = text.trimmingCharacters(in: .whitespaces), key = text.lowercased()
        func rest(_ leads: [String]) -> String? {
            leads.first { key.hasPrefix($0 + " ") }.map { String(text.dropFirst($0.count + 1)).trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        switch key {
        case "stop timer", "cancel timer", "timer stop", "timer off": return .stopTimer
        case "awake", "keep awake", "stay awake": return .awake(.endless)
        default: break
        }
        if let words = rest(["add task", "new task", "task", "todo", "remind me to"]) { return .task(words) }
        if let words = rest(["add note", "note"]) { return .note(words) }
        if let words = rest(["add event", "new event", "create event", "event", "schedule"]), let event = QuickAdd.parse(words, on: now, now: now, calendar: .current) {
            return .event(words, event)
        }
        if let words = rest(["keep awake until", "keep awake till", "stay awake until", "awake until", "awake till"]) { return TimeAnswer(now: now).next(words).map(QuickAction.awakeUntil) }
        if let words = rest(["keep awake for", "keep awake", "awake for", "awake"]), let seconds = seconds(words) {
            return KeepAwake.Span.allCases.first { $0.seconds == TimeInterval(seconds) }.map(QuickAction.awake)
        }
        if let words = rest(["focus for", "focus"]) { return focus(words) }
        let length = rest(["timer for", "timer", "countdown"]) ?? (key.hasSuffix(" timer") ? String(key.dropLast(6)) : nil)
        return length.flatMap(seconds).map { .timer($0) } ?? rest(["timer for", "timer"]).flatMap(timer)
    }

    /// "10 pasta" or "1h 30m for the roast". The longest start that is a length counts as one.
    private static func timer(_ words: String) -> QuickAction? {
        let parts = words.split(separator: " ", omittingEmptySubsequences: true)
        for count in (1..<max(parts.count, 1)).reversed() {
            guard let time = seconds(parts[..<count].joined()) else { continue }
            let rest = parts[count...].first?.lowercased() == "for" ? parts[(count + 1)...] : parts[count...]
            return RoundName.clean(rest.joined(separator: " ")).map { .timer(time, name: $0) }
        }
        return nil
    }

    /// "25 on the report", "on the report" or only "25". Other words are more likely to name a file.
    private static func focus(_ words: String) -> QuickAction? {
        let parts = words.split(separator: " ", omittingEmptySubsequences: true)
        let on = parts.firstIndex { $0.lowercased() == "on" }
        let length = parts[..<(on ?? parts.endIndex)].joined(separator: " "), name = on.flatMap { RoundName.clean(parts[($0 + 1)...].joined(separator: " ")) }
        if length.isEmpty { return name.map { .focus(minutes: nil, on: $0) } }
        guard let time = seconds(length), FocusSession.limits.contains(time) else { return nil }
        return .focus(minutes: time / 60, on: name)
    }

    /// "10" is minutes. Also "90s", "1h 30m", "1h30", "1.5 hours" and "1,5 hours".
    static func seconds(_ text: String) -> Int? {
        let units: [String: Double] = ["": 60, "h": 3600, "hr": 3600, "hrs": 3600, "hour": 3600, "hours": 3600, "m": 60, "min": 60, "mins": 60, "minute": 60, "minutes": 60,
                                       "s": 1, "sec": 1, "secs": 1, "second": 1, "seconds": 1]
        var total = 0.0, rest = Substring(text.lowercased().filter { !$0.isWhitespace }.replacing(#/(\d),(\d{1,2})(?!\d)/#) { "\($0.1).\($0.2)" })
        guard !rest.isEmpty else { return nil }
        while !rest.isEmpty {
            let number = rest.prefix { $0.isASCII && $0.isNumber || $0 == "." }
            rest = rest.dropFirst(number.count)
            let unit = rest.prefix { $0.isLetter }
            rest = rest.dropFirst(unit.count)
            guard let value = Double(number), let scale = units[String(unit)] else { return nil }
            total += value * scale
        }
        return (1...Double(Countdown.longest)).contains(total) ? Int(total.rounded()) : nil
    }

    private static func when(_ event: NewEvent) -> String {
        let day = event.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        guard !event.isAllDay else { return "\(day), all day. Type a time such as 1pm to change that." }
        return "\(day), \((event.start..<event.end).formatted(date: .omitted, time: .shortened))"
    }

    private static func length(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide))
    }
}
