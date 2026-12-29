import SwiftUI

struct EventList: View {
    let model: CalendarModel
    let isWide: Bool

    private static let nowID = "now"

    var body: some View {
        if let schedule = model.schedule(for: model.selectedDay) {
            if schedule.events.isEmpty {
                message(model.hidesEverything ? "All calendars are hidden" : "No events")
            } else {
                list(schedule)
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
                        EventRow(event: event, time: schedule.timeText(for: event), isPast: schedule.isPast(event, at: model.now), isWide: isWide)
                    }
                    if nowIndex == schedule.events.count { NowLine().id(Self.nowID) }
                }
            }
            .scrollIndicators(.never)
            .onAppear { reveal(schedule, proxy) }
            .onChange(of: model.selectedDay) { reveal(schedule, proxy) }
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
    @State private var isHovering = false

    var body: some View {
        Button { CalendarLinks.open(event) } label: {
            HStack(spacing: 8) {
                Capsule().fill(event.color).frame(width: 3)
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
            .background(isHovering ? Theme.raised : .clear, in: .rect(cornerRadius: 6, style: .continuous))
            .contentShape(.rect)
            .opacity(isPast ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(event.title)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title), \(time)")
        .accessibilityHint("Opens in Calendar")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { CalendarLinks.open(event) }
    }

    private var title: some View { Text(event.title).font(.islandTitle).foregroundStyle(Theme.primary).lineLimit(1) }
    private var timeLabel: some View { Text(time).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1) }
}
