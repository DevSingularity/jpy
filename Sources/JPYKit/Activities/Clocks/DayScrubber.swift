import SwiftUI

/// Maps a day to a width and back. The bands and the slider share it, so they always line up.
struct DayScale: Equatable {
    let window: DateInterval
    let width: CGFloat

    func x(_ date: Date) -> CGFloat {
        min(max(date.timeIntervalSince(window.start) / window.duration, 0), 1) * width
    }

    func date(_ x: CGFloat) -> Date {
        window.start.addingTimeInterval(min(max(x / max(width, 1), 0), 1) * window.duration)
    }
}

/// One day of your time. The thumb sits where the pointer is, a quarter of an hour at a time.
struct DayScrubber: View {
    static let height: CGFloat = 24

    let model: ClocksModel
    @State private var isHovering = false
    @State private var isDragging = false
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            let scale = DayScale(window: model.day, width: proxy.size.width)
            let x = scale.x(model.targetDate)
            ZStack(alignment: .topLeading) {
                Capsule().fill(isHovering || isDragging ? Theme.raisedHover : Theme.raised)
                HourMarks(marks: marks(in: scale), thumb: x)
                Capsule()
                    .fill(Theme.primary)
                    .frame(width: 8, height: Self.height)
                    .overlay { if isFocused { Capsule().strokeBorder(Theme.violet, lineWidth: 2).padding(-3) } }
                    .offset(x: min(max(x - 4, 0), proxy.size.width - 8))
            }
            .contentShape(.rect)
            .onHover { isHovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        model.pick(scale.date(value.location.x))
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(height: Self.height)
        // Before the focus, or VoiceOver is not told that it is here.
        .accessibilityElement()
        .accessibilityLabel("Time to compare")
        .accessibilityValue("\(model.dayLabel), \(model.localEntry.spokenTime)")
        .accessibilityAddTraits(.isStaticText)
        .accessibilityAdjustableAction { model.step(byMinutes: $0 == .increment ? ClockMath.step : -ClockMath.step) }
        .accessibilityAction(named: "Mark this hour as free or not") { model.toggleFreeHour() }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { model.step(byMinutes: -ClockMath.step); return .handled }
        .onKeyPress(.rightArrow) { model.step(byMinutes: ClockMath.step); return .handled }
        .onKeyPress(.space, phases: .down) { _ in model.toggleFreeHour(); return .handled }
        .help("Drag to move every clock. With the keyboard, use the arrows, and space to mark an hour as free.")
    }

    private func marks(in scale: DayScale) -> [HourMarks.Mark] {
        let calendar = Calendar.gregorian(in: model.localTimeZone)
        return [3, 6, 9, 12, 15, 18, 21].compactMap { hour in
            guard let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: scale.window.start) else { return nil }
            let title = model.uses24Hour ? "\(hour)" : "\(hour % 12 == 0 ? 12 : hour % 12) \(hour < 12 ? "AM" : "PM")"
            return HourMarks.Mark(x: scale.x(date), title: title)
        }
    }
}

private struct HourMarks: View {
    struct Mark: Hashable {
        let x: CGFloat
        let title: String
    }

    let marks: [Mark]
    let thumb: CGFloat

    var body: some View {
        ForEach(marks, id: \.self) { mark in
            Text(mark.title)
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .fixedSize()
                .opacity(abs(mark.x - thumb) < 24 ? 0 : 1)
                .position(x: mark.x, y: DayScrubber.height / 2)
        }
        .accessibilityHidden(true)
    }
}

/// Today, Tomorrow or the date, with a step either way. Clicking the name returns to now.
struct DayStepper: View {
    let model: ClocksModel

    var body: some View {
        HStack(spacing: 0) {
            step("chevron.left", "Previous day", -1).disabled(!model.canGoBack)
            Button(action: model.resetToNow) {
                Text(model.dayLabel)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(model.isShifted ? "Back to now" : "Showing now")
            .accessibilityHint(model.isShifted ? "Goes back to now" : "")
            step("chevron.right", "Next day", 1)
        }
        .frame(height: DayScrubber.height)
    }

    private func step(_ symbol: String, _ label: String, _ days: Int) -> some View {
        StepButton(symbol: symbol, label: label) { model.stepDay(days) }
    }
}

private struct StepButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(isHovering ? Theme.primary : Theme.secondary)
                .frame(width: 24, height: 24)
                .background(isHovering ? Theme.raisedHover : .clear, in: .circle)
                .contentShape([.interaction, .focusEffect], .circle)
        }
        .buttonStyle(BareButtonStyle())
        .buttonRepeatBehavior(.enabled)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
