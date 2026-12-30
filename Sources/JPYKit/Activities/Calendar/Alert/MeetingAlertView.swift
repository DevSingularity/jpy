import SwiftUI

/// One display: everything behind it darker, and the card in the middle.
struct MeetingAlertView: View {
    let card: MeetingAlertCard
    var canWaitForTheStart = false
    var actions = Actions()
    /// Pictures start with it on screen.
    var isStill = false
    @State private var isHere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Actions {
        var join: (CalendarEvent) -> Void = { _ in }
        var snooze: (_ untilTheStart: Bool) -> Void = { _ in }
        var dismiss: () -> Void = {}
    }

    private static let inset = Theme.margin * 2

    var body: some View {
        let isShown = isHere || isStill
        ZStack {
            Color.black.opacity(0.62)
                .contentShape(.rect)
                .onTapGesture(perform: actions.dismiss)
                .accessibilityHidden(true)
            panel
                .scaleEffect(isShown || reduceMotion ? 1 : 0.97)
                .padding(40)
        }
        .opacity(isShown ? 1 : 0)
        .onAppear { withAnimation(reduceMotion ? Theme.calm : Theme.open) { isHere = true } }
        .foregroundStyle(Theme.primary)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: ActivityID.calendar.symbol).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true)
                Text(card.when).font(.islandTitle)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.red)
            Text(card.title)
                .font(.islandHero)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            if card.lines.count == 1, let line = card.lines.first {
                details(line).padding(.top, 12)
            } else if !card.lines.isEmpty {
                VStack(spacing: 6) { ForEach(card.lines) { row($0) } }.padding(.top, 14)
                if card.more > 0 { Text("And \(card.more) more").font(.islandBody).foregroundStyle(Theme.secondary).padding(.top, 10) }
            }
            buttons.padding(.top, Self.inset)
        }
        .padding(Self.inset)
        .frame(maxWidth: Theme.panelWidth)
        .background(Theme.ink)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.track, lineWidth: 0.5) }
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func details(_ line: MeetingAlertCard.Line) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            detail("clock", line.time)
            if let place = line.place { detail("mappin", place) }
            if let people = line.people { detail("person.2", people) }
        }
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).frame(width: 16).accessibilityHidden(true)
            Text(text).font(.islandTitle).lineLimit(1)
        }
        .foregroundStyle(Theme.secondary)
    }

    private func row(_ line: MeetingAlertCard.Line) -> some View {
        HStack(spacing: 12) {
            EventMark(event: line.event, width: line.event.openAnswer == nil ? 3 : 5).frame(height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.title).font(.islandTitle).lineLimit(1)
                Text([line.when, line.time, line.place].compactMap { $0 }.joined(separator: " · ")).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if line.event.meeting != nil {
                Button("Join") { actions.join(line.event) }
                    .buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.red))
                    .accessibilityLabel("Join \(line.title)")
            }
        }
        .padding(.horizontal, Theme.margin)
        .frame(height: 56)
        .background(Theme.surface, in: .rect(cornerRadius: Theme.tileRadius, style: .continuous))
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            button("Dismiss", action: actions.dismiss).help("Escape does the same")
            button("Snooze 1 minute") { actions.snooze(false) }
            if canWaitForTheStart { button("Snooze until the start") { actions.snooze(true) } }
            Spacer(minLength: 0)
            if let call = card.call {
                button("Join", kind: .filled, tint: Theme.red) { actions.join(call) }.accessibilityLabel("Join the call")
            }
        }
    }

    private func button(_ title: String, kind: IslandButtonStyle.Kind = .quiet, tint: Color = Theme.primary, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).lineLimit(1).fixedSize().padding(.horizontal, kind == .filled ? 16 : 4).frame(height: 40) }
            .buttonStyle(IslandButtonStyle(kind: kind, tint: tint))
    }
}
