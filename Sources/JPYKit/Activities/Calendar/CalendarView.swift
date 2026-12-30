import SwiftUI

struct CalendarView: View {
    let model: CalendarModel
    let size: ActivitySize

    var body: some View {
        Tile {
            switch model.access {
            case nil: Notice(symbol: ActivityID.calendar.symbol, title: "Loading events")
            case .granted where model.list?.sources.isEmpty == true:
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
            Notice(symbol: "lock.fill", title: "Calendar access is restricted", message: "A rule on this Mac blocks it.",
                   actionTitle: "Open System Settings", action: CalendarLinks.openPrivacySettings)
        case .writeOnly where !model.requestFailed:
            Notice(symbol: "lock.fill", title: "jpy can only add events", message: "Allow full access to see your day.",
                   actionTitle: "Allow full access", action: model.requestAccess)
        case .notAsked where !model.requestFailed:
            Notice(symbol: "calendar", title: "See your day here", message: "Events are read on this Mac only.",
                   actionTitle: "Allow calendar access", action: model.requestAccess)
        default:
            Notice(symbol: "lock.fill", title: "Calendar access is off", message: "Allow full access for jpy in System Settings.",
                   actionTitle: "Open System Settings", action: CalendarLinks.openPrivacySettings)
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
                    HStack(spacing: 2) {
                        month
                        Spacer(minLength: 0)
                        today.padding(.trailing, 4)
                        if model.month == nil { WeekArrows(model: model) }
                        add
                    }
                    .tileHeader()
                    // The strip says the day. While a month takes its place in the pane, the number does.
                    if model.month == nil {
                        countdown
                        Spacer(minLength: 0)
                        DayStripView(model: model, count: 7)
                    } else {
                        Spacer(minLength: 0)
                        weekday
                        number
                        countdown
                    }
                }
                .frame(width: 274)
                .focusSection()
                pane(isWide: true).focusSection()
            }
        } else {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    weekday
                    number
                    month
                    countdown.padding(.top, 2)
                    Spacer(minLength: 0)
                    actions
                }
                .frame(width: 84, alignment: .leading)
                .focusSection()
                VStack(spacing: 8) {
                    if model.draft == nil, model.month == nil, model.opened == nil { DayStripView(model: model, count: 5).focusSection() }
                    pane(isWide: false).focusSection()
                }
                .focusSection()
            }
        }
    }

    @ViewBuilder
    private func pane(isWide: Bool) -> some View {
        if model.draft != nil {
            EventComposer(model: model)
        } else if let event = model.opened {
            EventPane(model: model, event: event).id(event.id)
        } else if model.month != nil {
            MonthGrid(model: model)
        } else {
            EventList(model: model, isWide: isWide)
        }
    }

    private var number: some View { Text(day, format: .dateTime.day()).font(.islandHero).frame(height: 40).opticalMargin("\(model.calendar.component(.day, from: day))") }
    private var weekday: some View {
        Text(day, format: .dateTime.weekday(.wide)).font(.islandTitle).lineLimit(1).minimumScaleFactor(0.85)
    }
    private var month: some View {
        Button(action: model.toggleMonth) {
            HStack(spacing: 3) {
                Text(day, format: .dateTime.month(.wide)).font(size == .full ? .islandValue : .islandBody).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(model.month == nil ? 0 : 180))
            }
            .foregroundStyle(size == .full ? Theme.primary : Theme.secondary)
            .frame(height: size == .full ? 28 : 24)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 6))
        // Room to hit it, without pushing the lines around it apart.
        .padding(.vertical, -4)
        .help(model.month == nil ? "Pick a day in the month" : "Back to the day")
        .accessibilityHint(model.month == nil ? "Shows the whole month" : "Hides the month")
    }

    /// How long until the next event today.
    @ViewBuilder
    private var countdown: some View {
        if day == model.today, let events = model.schedule(for: day)?.events.filter({ !model.isSkipped($0) }) {
            let soon = NextEvent.due(in: events, at: model.now, notice: model.options.notice)
            if let next = soon ?? NextEvent.upcoming(in: events, after: model.now) {
                let text = NextEvent.wait(next.start.timeIntervalSince(model.now))
                Text(text == "now" ? "Now" : "Next \(text)")
                    .font(.islandCaption)
                    .foregroundStyle(soon == nil ? Theme.secondary : Theme.primary)
                    .lineLimit(1)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(Theme.content, value: text)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 4) {
            add.background(Theme.raised, in: .circle)
            today
        }
    }

    @ViewBuilder
    private var add: some View {
        if model.draft == nil { IconButton(symbol: "plus", label: "New event") { model.draft = .init() } }
    }

    @ViewBuilder
    private var today: some View {
        if day != model.today {
            Button { model.select(model.today) } label: { Text("Today").font(.islandBody).fixedSize().padding(.horizontal, 8).frame(height: 28) }
                .buttonStyle(ChipStyle(radius: 14))
        }
    }
}
