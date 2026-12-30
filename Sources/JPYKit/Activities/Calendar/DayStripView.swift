import SwiftUI

struct DayStripView: View {
    let model: CalendarModel
    let count: Int
    @FocusState private var focused: Date?

    @Environment(\.layoutDirection) private var direction

    private var isWeek: Bool { model.options.strip != .centred }
    /// A whole week on half a page.
    private var isTight: Bool { isWeek && count < 7 }
    /// On a whole page the strip is the date.
    private var isLarge: Bool { count == 7 }
    private var height: CGFloat { isLarge ? 56 : 40 }

    var body: some View {
        HStack(spacing: 0) {
            // On a whole page they stand beside the month.
            if !isLarge { arrow(back: true) }
            ForEach(DayStrip.days(for: model.options.strip, showing: model.selectedDay, count: count, calendar: model.calendar), id: \.self) { day in
                cell(day).frame(maxWidth: .infinity)
            }
            if !isLarge { arrow(back: false) }
        }
        .frame(height: height)
        // A day on the strip is a choice, so the arrows choose as they go.
        .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
            guard focused != nil else { return .ignored }
            model.move(by: (press.key == .rightArrow) == (direction == .leftToRight) ? 1 : -1)
            focused = model.selectedDay
            return .handled
        }
    }

    private func arrow(back: Bool) -> some View {
        let label = model.stepLabel(back: back)
        return Button { model.step(back: back) } label: {
            Image(systemName: back ? "chevron.left" : "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 24, height: height)
        }
        .buttonStyle(ChipStyle(fill: .clear, radius: 8))
        // A whole week leaves no room, so the arrows reach into the margins.
        .padding(back ? .leading : .trailing, isTight ? -10 : 0)
        .help(label)
        .accessibilityLabel(label)
    }

    private func cell(_ day: Date) -> some View {
        let isSelected = day == model.selectedDay
        let dots = model.schedule(for: day)?.dots ?? []
        return Button { model.select(day) } label: {
            VStack(spacing: 1) {
                Text(day, format: .dateTime.weekday(.narrow)).font(.islandCaption).foregroundStyle(Theme.secondary)
                Text(day, format: .dateTime.day()).font(isLarge ? .islandValue : .islandTitle).foregroundStyle(day == model.today && !isSelected ? Theme.red : Theme.primary)
                HStack(spacing: 2) {
                    ForEach(dots) { Circle().fill($0.color).frame(width: 4, height: 4) }
                }
                .frame(height: 4)
            }
            .frame(width: isLarge ? 30 : isTight ? 21 : 26, height: height)
        }
        .focused($focused, equals: day)
        .buttonStyle(ChipStyle(fill: isSelected ? Theme.raisedHover : .clear, radius: 8))
        .accessibilityLabel(Text(day, format: .dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(dots.isEmpty ? "" : "Has events")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The arrows of the strip where it has a whole page.
struct WeekArrows: View {
    let model: CalendarModel

    var body: some View {
        IconButton(symbol: "chevron.left", label: model.stepLabel(back: true)) { model.step(back: true) }
        IconButton(symbol: "chevron.right", label: model.stepLabel(back: false)) { model.step(back: false) }
    }
}

private extension CalendarModel {
    var stepsByWeek: Bool { options.strip != .centred }
    func stepLabel(back: Bool) -> String { "\(back ? "Previous" : "Next") \(stepsByWeek ? "week" : "day")" }
    func step(back: Bool) { move(by: (back ? -1 : 1) * (stepsByWeek ? 7 : 1)) }
}
