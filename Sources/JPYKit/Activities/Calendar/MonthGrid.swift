import SwiftUI

/// A whole month to jump to a day.
struct MonthGrid: View {
    let model: CalendarModel
    @FocusState private var focused: Date?

    var body: some View {
        let weeks = model.weeks
        HStack(spacing: 2) {
            arrow("chevron.left", "Previous month", -1)
            VStack(spacing: 0) {
                if let month = model.month {
                    Text(month, format: .dateTime.month(.wide).year()).font(.islandCaption).frame(height: 15).accessibilityAddTraits(.isHeader)
                }
                HStack(spacing: 0) {
                    ForEach(weeks.first ?? [], id: \.self) { day in
                        Text(day, format: .dateTime.weekday(.narrow)).font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 13)
                .accessibilityHidden(true)
                ForEach(weeks, id: \.first) { week in
                    HStack(spacing: 0) { ForEach(week, id: \.self) { cell($0).frame(maxWidth: .infinity) } }
                        .frame(maxHeight: 22)
                }
            }
            .frame(maxHeight: .infinity)
            arrow("chevron.right", "Next month", 1)
        }
        .arrowKeys(through: Array(weeks.joined()), columns: 7, focus: $focused)
        .onAppear { if TileFocus.keyboardOpenedIt { focused = model.selectedDay } }
    }

    private func arrow(_ symbol: String, _ label: String, _ count: Int) -> some View {
        Button { model.moveMonth(by: count) } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 24, height: 40)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 8))
        .help(label)
        .accessibilityLabel(label)
    }

    private func cell(_ day: Date) -> some View {
        let isSelected = day == model.selectedDay, dots = model.schedule(for: day)?.dots ?? []
        let isInMonth = model.month.map { model.calendar.isDate(day, equalTo: $0, toGranularity: .month) } ?? false
        return Button { model.select(day) } label: {
            Text(day, format: .dateTime.day())
                .font(.islandCaption)
                .foregroundStyle(day == model.today ? Theme.red : isInMonth ? Theme.primary : Theme.tertiary)
                .frame(maxWidth: 28, maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    HStack(spacing: 2) { ForEach(dots) { Circle().fill($0.color).frame(width: 3, height: 3) } }
                        .opacity(isInMonth ? 1 : 0.4)
                }
        }
        .focused($focused, equals: day)
        .buttonStyle(ChipStyle(fill: isSelected ? Theme.raisedHover : .clear, radius: 6))
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(dots.isEmpty ? "" : "Has events")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
