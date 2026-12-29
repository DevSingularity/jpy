import SwiftUI

struct DayStripView: View {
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
            Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 20, height: 40)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 8))
        .help(label)
        .accessibilityLabel(label)
    }

    private func cell(_ day: Date) -> some View {
        let isSelected = day == model.selectedDay
        let dots = model.schedule(for: day)?.dots ?? []
        return Button { model.select(day) } label: {
            VStack(spacing: 1) {
                Text(day, format: .dateTime.weekday(.narrow)).font(.islandCaption).foregroundStyle(Theme.secondary)
                Text(day, format: .dateTime.day()).font(.islandTitle).foregroundStyle(day == model.today && !isSelected ? Theme.red : Theme.primary)
                HStack(spacing: 2) {
                    ForEach(dots) { Circle().fill($0.color).frame(width: 4, height: 4) }
                }
                .frame(height: 4)
            }
            .frame(width: 26, height: 40)
        }
        .buttonStyle(ChipStyle(fill: isSelected ? Theme.raisedHover : .clear, radius: 8))
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(dots.isEmpty ? "" : "Has events")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
