import SwiftUI

struct EventList: View {
    let model: CalendarModel
    let isWide: Bool

    private static let nowID = "now"
    @FocusState private var focused: Row?

    /// An event that lasts several days has a row in each.
    struct Row: Hashable {
        var day: Date
        var event: CalendarEvent.ID
    }

    var body: some View {
        if let agenda = model.agenda(), let first = agenda.first {
            if agenda.contains(where: { !$0.events.isEmpty }) {
                list(first, later: agenda.dropFirst())
            } else if model.hidesEverything {
                message("All calendars are hidden")
            } else {
                EmptyDay(model: model)
            }
        } else {
            message("Loading events")
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.islandBody).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(_ schedule: DaySchedule, later: ArraySlice<DaySchedule>) -> some View {
        let nowIndex = schedule.nowIndex(at: model.now)
        return ScrollViewReader { proxy in
            FadingScroll(bleeds: true) {
                VStack(alignment: .leading, spacing: isWide ? 0 : 6) {
                    ForEach(Array(schedule.events.enumerated()), id: \.element.id) { index, event in
                        if index == nowIndex { NowLine().id(Self.nowID) }
                        row(event, in: schedule)
                    }
                    if nowIndex == schedule.events.count { NowLine().id(Self.nowID) }
                    ForEach(later, id: \.interval) { day in
                        DayHeader(day: day.interval.start, today: model.today, calendar: model.calendar)
                        ForEach(day.events) { row($0, in: day) }
                    }
                }
            }
            .arrowKeys(through: ([schedule] + later).flatMap { day in day.events.map { Row(day: day.interval.start, event: $0.id) } }, focus: $focused)
            .onChange(of: focused) { if let focused { proxy.scrollTo(focused) } }
            .onAppear { reveal(schedule, proxy) }
        }
        .id(model.selectedDay)
    }

    private func row(_ event: CalendarEvent, in schedule: DaySchedule) -> some View {
        let row = Row(day: schedule.interval.start, event: event.id)
        return EventRow(event: event, time: schedule.timeText(for: event), isPast: schedule.isPast(event, at: model.now), isWide: isWide,
                        offersCall: NextEvent.offersCall(event, among: schedule.events, at: model.now),
                        isLive: NextEvent.isLive(event, at: model.now, notice: model.options.notice), row: row, focus: $focused,
                        open: { model.open(event) }, join: { model.join(event) })
            .contextMenu { menu(event) }
            .id(row)
    }

    @ViewBuilder
    private func menu(_ event: CalendarEvent) -> some View {
        if let meeting = event.meeting {
            if event.end > model.now { Button("Join") { model.join(event) } }
            Button("Copy the \(meeting.service) link") { model.copyLink(meeting) }
        }
        if model.canSkip(event) {
            Button(model.isSkipped(event) ? "Announce again" : "Do not announce") { model.skip(event, !model.isSkipped(event)) }
        }
        Button("Write a note") { model.startNote(for: event) }
        if model.canCountDown(to: event) { Button("Count down to this") { model.startCountdown(to: event) } }
        Button("Open in Calendar") { CalendarLinks.open(event) }
    }

    /// Skips what is over, so the list opens on what matters.
    private func reveal(_ schedule: DaySchedule, _ proxy: ScrollViewProxy) {
        guard schedule.nowIndex(at: model.now) != nil, schedule.events.contains(where: { schedule.isPast($0, at: model.now) }) else { return }
        let current = schedule.events.first { !$0.isAllDay && $0.start <= model.now && $0.end > model.now }
        if let current { proxy.scrollTo(Row(day: schedule.interval.start, event: current.id), anchor: .top) } else { proxy.scrollTo(Self.nowID, anchor: .top) }
    }
}

/// An empty day points at the next event instead of ending there.
private struct EmptyDay: View {
    let model: CalendarModel

    var body: some View {
        VStack(spacing: 6) {
            Text("Nothing planned").font(.islandTitle)
            if let next = model.nextEvent(after: model.selectedDay) {
                Button { model.select(next.start) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(next.color).frame(width: 6, height: 6)
                        Text("\(next.start.formatted(.dateTime.weekday(.abbreviated))), \(next.title)").font(.islandCaption).lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                }
                .buttonStyle(ChipStyle())
                .accessibilityLabel("Next event, \(next.title)")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DayHeader: View {
    let day: Date
    let today: Date
    let calendar: Calendar

    private var isTomorrow: Bool { day == DayStrip.shift(today, by: 1, calendar: calendar) }

    var body: some View {
        Text(isTomorrow ? "Tomorrow" : day.formatted(.dateTime.weekday(.wide).day()))
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct NowLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Theme.red).frame(width: 5, height: 5)
            Rectangle().fill(Theme.red).frame(height: 1.5)
        }
        // The list opens on this line, which should not fade at the top.
        .padding(.top, 4)
        .accessibilityHidden(true)
    }
}

/// The calendar's color, hollow while an invitation is open.
struct EventMark: View {
    let event: CalendarEvent
    let width: CGFloat

    var body: some View {
        if event.openAnswer == nil {
            Capsule().fill(event.color).frame(width: width)
        } else {
            Capsule().strokeBorder(event.color, lineWidth: 1.5).frame(width: width)
        }
    }
}

private struct EventRow: View {
    let event: CalendarEvent
    let time: String
    let isPast: Bool
    let isWide: Bool
    let offersCall: Bool
    let isLive: Bool
    let row: EventList.Row
    let focus: FocusState<EventList.Row?>.Binding
    let open: () -> Void
    let join: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: open) {
                HStack(spacing: 8) {
                    EventMark(event: event, width: isOpen ? 5 : 3).opacity(isFaint ? 0.4 : 1)
                    if isWide {
                        title.layoutPriority(1)
                        Spacer(minLength: 8)
                        timeLabel
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            title
                            timeLabel
                        }
                        Spacer(minLength: 0)
                    }
                }
                .padding(.vertical, isWide ? 2 : 0)
                .frame(height: isWide ? 24 : 30)
            }
            .focused(focus, equals: row)
            .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 6))
            .help(event.title)
            .accessibilityLabel([event.title, time, place, event.isDeclined ? "declined" : openAnswer].compactMap { $0 }.joined(separator: ", "))
            .accessibilityHint("Shows place, people and notes")
            if offersCall, let meeting = event.meeting {
                Button(action: join) {
                    Text("Join").font(.islandCaption).foregroundStyle(isLive ? Color.black : Theme.primary)
                        .frame(width: 42, height: 24)
                }
                .buttonStyle(isLive ? ChipStyle(fill: Theme.red, hover: Theme.red.opacity(0.88)) : ChipStyle())
                .help("Join on \(meeting.service)")
                .accessibilityLabel("Join \(event.title) on \(meeting.service)")
            }
        }
    }

    /// Only while there is still something to decide.
    private var openAnswer: String? { isPast ? nil : event.openAnswer }
    private var isOpen: Bool { openAnswer != nil }
    private var isFaint: Bool { isPast || event.isDeclined }
    private var title: some View {
        Text(event.title).font(.islandTitle).strikethrough(event.isDeclined).foregroundStyle(isFaint ? Theme.tertiary : Theme.primary).lineLimit(1)
    }
    /// Where to go is worth knowing until it is over.
    private var place: String? { isFaint ? nil : event.shownPlace }

    /// The place gives way first, then the answer. The hollow mark still says it.
    private var timeLabel: some View {
        let answer = openAnswer, short = isFaint ? nil : event.shortPlace
        let texts = [[answer, time, place], [answer, time, short], [time, short], [answer, time], [time]].map { $0.compactMap { $0 }.joined(separator: " · ") }
        return ViewThatFits(in: .horizontal) {
            ForEach(Array(texts.enumerated()), id: \.offset) { Text($0.element) }
        }
        .font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
    }
}
