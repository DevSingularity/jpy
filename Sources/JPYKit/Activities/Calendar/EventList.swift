import SwiftUI

struct EventList: View {
    let model: CalendarModel
    let isWide: Bool

    private static let nowID = "now"

    var body: some View {
        if let schedule = model.schedule(for: model.selectedDay) {
            if !schedule.events.isEmpty {
                list(schedule)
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

    private func list(_ schedule: DaySchedule) -> some View {
        let nowIndex = schedule.nowIndex(at: model.now)
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: isWide ? 2 : 6) {
                    ForEach(Array(schedule.events.enumerated()), id: \.element.id) { index, event in
                        if index == nowIndex { NowLine().id(Self.nowID) }
                        EventRow(event: event, time: schedule.timeText(for: event), isPast: schedule.isPast(event, at: model.now), isWide: isWide,
                                 offersCall: NextEvent.offersCall(event, among: schedule.events, at: model.now),
                                 isLive: NextEvent.isLive(event, at: model.now))
                    }
                    if nowIndex == schedule.events.count { NowLine().id(Self.nowID) }
                }
            }
            .scrollIndicators(.never)
            .onAppear { reveal(schedule, proxy) }
        }
        .id(model.selectedDay)
    }

    /// Skips what is over, so the list opens on what matters.
    private func reveal(_ schedule: DaySchedule, _ proxy: ScrollViewProxy) {
        guard schedule.nowIndex(at: model.now) != nil, schedule.events.contains(where: { schedule.isPast($0, at: model.now) }) else { return }
        let current = schedule.events.first { !$0.isAllDay && $0.start <= model.now && $0.end > model.now }
        proxy.scrollTo(current?.id ?? Self.nowID, anchor: .top)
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

private struct NowLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Theme.red).frame(width: 5, height: 5)
            Rectangle().fill(Theme.red).frame(height: 1.5)
        }
        .accessibilityElement()
        .accessibilityLabel("Now")
    }
}

private struct EventRow: View {
    let event: CalendarEvent
    let time: String
    let isPast: Bool
    let isWide: Bool
    let offersCall: Bool
    let isLive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button { CalendarLinks.open(event) } label: {
                HStack(spacing: 8) {
                    Capsule().fill(event.color).opacity(isPast ? 0.4 : 1).frame(width: 3)
                    if isWide {
                        title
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
                .frame(height: isWide ? 22 : 30)
            }
            .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 6))
            .help(event.title)
            .accessibilityLabel("\(event.title), \(time)")
            .accessibilityHint("Opens in Calendar")
            if offersCall, let meeting = event.meeting {
                Button { CalendarLinks.join(meeting) } label: {
                    Text("Join").font(.islandCaption).foregroundStyle(isLive ? Color.black : Theme.primary)
                        .frame(width: 42, height: isWide ? 20 : 24)
                }
                .buttonStyle(isLive ? ChipStyle(fill: Theme.red, hover: Theme.red.opacity(0.88)) : ChipStyle())
                .help("Join on \(meeting.service)")
                .accessibilityLabel("Join \(event.title) on \(meeting.service)")
            }
        }
    }

    private var title: some View {
        Text(event.title).font(.islandTitle).foregroundStyle(isPast ? Theme.tertiary : Theme.primary).lineLimit(1)
    }
    private var timeLabel: some View { Text(time).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1) }
}
