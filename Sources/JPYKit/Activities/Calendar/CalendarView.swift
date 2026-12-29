import SwiftUI

struct CalendarView: View {
    let model: CalendarModel
    let size: ActivitySize

    var body: some View {
        Tile {
            switch model.access {
            case .granted where model.sources?.isEmpty == true:
                Notice(symbol: "calendar", title: "No calendars", message: "Add an account or a calendar in Calendar.",
                       actionTitle: "Open Calendar", action: CalendarLinks.openCalendar)
            case .granted: CalendarDay(model: model, size: size)
            case .notAsked, .writeOnly, .denied, .restricted: CalendarAccessNotice(model: model)
            }
        }
    }
}

private struct CalendarAccessNotice: View {
    let model: CalendarModel

    var body: some View {
        switch model.access {
        case .restricted:
            Notice(symbol: "calendar.badge.exclamationmark", title: "Calendar access is restricted", message: "This Mac's settings block it.",
                   actionTitle: "Open settings", action: CalendarLinks.openPrivacySettings)
        case .writeOnly where !model.requestFailed:
            Notice(symbol: "calendar.badge.exclamationmark", title: "jpy can only add events", message: "Allow full access to see your day.",
                   actionTitle: "Allow full access", action: model.requestAccess)
        case .notAsked where !model.requestFailed:
            Notice(symbol: "calendar", title: "See your day here", message: "Events stay on this Mac.",
                   actionTitle: "Allow calendar access", action: model.requestAccess)
        default:
            Notice(symbol: "calendar.badge.exclamationmark", title: "Calendar access is off", message: "Turn on full access for jpy in settings.",
                   actionTitle: "Open settings", action: CalendarLinks.openPrivacySettings)
        }
    }
}

private struct CalendarDay: View {
    let model: CalendarModel
    let size: ActivitySize

    private var day: Date { model.selectedDay }

    var body: some View {
        if size == .full {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 10) {
                        number
                        VStack(alignment: .leading, spacing: 1) {
                            weekday
                            month
                        }
                        .padding(.top, 5)
                        Spacer(minLength: 0)
                        todayButton
                    }
                    Spacer(minLength: 0)
                    DayStripView(model: model, count: 7)
                }
                .frame(width: 260)
                EventList(model: model, isWide: true)
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    weekday
                    number
                    month
                    Spacer(minLength: 0)
                    todayButton
                }
                .frame(width: 76, alignment: .leading)
                VStack(spacing: 8) {
                    DayStripView(model: model, count: 5)
                    EventList(model: model, isWide: false)
                }
            }
        }
    }

    private var number: some View { Text(day, format: .dateTime.day()).font(.islandHero).frame(height: 40) }
    private var weekday: some View {
        Text(day, format: .dateTime.weekday(.wide)).font(.islandTitle).foregroundStyle(Theme.red).lineLimit(1).minimumScaleFactor(0.85)
    }
    private var month: some View {
        Text(day, format: .dateTime.month(.wide)).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
    }

    @ViewBuilder
    private var todayButton: some View {
        if day != model.today {
            Button { model.select(model.today) } label: {
                Text("Today").font(.islandBody).padding(.horizontal, 10).frame(height: 24)
                    .background(Theme.raised, in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct DayStripView: View {
    let model: CalendarModel
    let count: Int

    var body: some View {
        HStack(spacing: 0) {
            arrow("chevron.left", "Previous day", -1)
            ForEach(DayStrip.days(around: model.selectedDay, count: count, calendar: model.calendar), id: \.self) { day in
                cell(day).frame(maxWidth: .infinity)
            }
            arrow("chevron.right", "Next day", 1)
        }
        .frame(height: 40)
    }

    private func arrow(_ symbol: String, _ label: String, _ days: Int) -> some View {
        Button { model.move(by: days) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary)
                .frame(width: 20, height: 40).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func cell(_ day: Date) -> some View {
        let isSelected = day == model.selectedDay
        let hasEvents = model.schedule(for: day)?.events.isEmpty == false
        return Button { model.select(day) } label: {
            VStack(spacing: 1) {
                Text(day, format: .dateTime.weekday(.narrow)).font(.islandCaption).foregroundStyle(Theme.secondary)
                Text(day, format: .dateTime.day()).font(.islandTitle).foregroundStyle(day == model.today ? Theme.red : Theme.primary)
                Circle().fill(hasEvents ? Theme.secondary : .clear).frame(width: 4, height: 4)
            }
            .frame(width: 26, height: 40)
            .background(isSelected ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(hasEvents ? "Has events" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
