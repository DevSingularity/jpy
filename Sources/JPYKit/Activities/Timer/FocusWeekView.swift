import SwiftUI

/// Focus this week, one quiet bar a day.
struct FocusWeekView: View {
    let week: FocusWeek

    private static let barHeight: CGFloat = 24
    private var calendar: Calendar { .current }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            HStack(alignment: .bottom, spacing: 5) { ForEach(week.days, content: bar) }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(TimerFormat.total(week.total)) this week").foregroundStyle(Theme.primary)
                Text("\(TimerFormat.total(week.lastTotal)) last week").foregroundStyle(Theme.secondary)
            }
            .font(.islandCaption)
            .fixedSize()
            .padding(.top, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Focus this week")
        .accessibilityValue(spoken)
    }

    private func bar(_ day: FocusWeek.Day) -> some View {
        let isToday = day.day == week.today
        return VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 2)
                .fill(day.seconds == 0 ? Theme.track : isToday ? Theme.orange : Theme.secondary)
                .frame(width: 10, height: max(2, Self.barHeight * week.level(of: day)))
                .frame(height: Self.barHeight, alignment: .bottom)
            Text(calendar.veryShortStandaloneWeekdaySymbols[day.day.weekday - 1])
                .font(.islandCaption)
                .foregroundStyle(isToday ? Theme.primary : Theme.secondary)
                .frame(width: 13)
        }
        .contentShape(.rect)
        .help("\(name(day)): \(TimerFormat.total(day.seconds))")
    }

    private func name(_ day: FocusWeek.Day) -> String { calendar.standaloneWeekdaySymbols[day.day.weekday - 1] }

    private var spoken: String {
        let days = week.days.filter { $0.seconds >= 60 }.map { "\(name($0)) \(TimerFormat.spoken($0.seconds / 60 * 60))" }
        return ([TimerFormat.spoken(week.total / 60 * 60), "last week \(TimerFormat.spoken(week.lastTotal / 60 * 60))"] + days).joined(separator: ", ")
    }
}
