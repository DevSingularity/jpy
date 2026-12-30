import SwiftUI

/// Where an event is, who comes and what its notes say. Nothing here changes the event.
struct EventPane: View {
    let model: CalendarModel
    let event: CalendarEvent
    @State private var late = Late.closed
    @State private var hasCopiedLink = false

    @FocusState private var isOnBack: Bool

    private enum Late { case closed, asking, copied }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Button { model.open(nil) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary).frame(width: 24, height: 24)
                }
                .buttonStyle(ChipStyle(fill: .clear, radius: 6))
                .help("Back to the day")
                .accessibilityLabel("Back to the day")
                .focused($isOnBack)
                .onAppear { if TileFocus.keyboardOpenedIt { isOnBack = true } }
                EventMark(event: event, width: event.openAnswer == nil ? 3 : 5).frame(height: 16)
                Text(event.title).font(.islandTitle).lineLimit(1).help(event.title).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                IconButton(symbol: "note.text", label: "Write a note about it") { model.writeNote(event.noteHeading(calendar: model.calendar)) }
                    .frame(height: 24)
            }
            FadingScroll {
                VStack(alignment: .leading, spacing: 3) {
                    line("clock", [time, model.list?.sources.first { $0.id == event.calendarID }?.title].compactMap { $0 }.joined(separator: " · "))
                    if let planned = event.plannedTime(here: model.calendar) { line("globe", planned) }
                    if let answer { line("envelope", answer) }
                    if let place = event.shownPlace {
                        Button { CalendarLinks.openMap(of: place) } label: { line("mappin", place).frame(minHeight: 24) }
                            .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 6))
                            .help("Open in Maps")
                            .accessibilityHint("Opens in Maps")
                    }
                    if let meeting = event.meeting {
                        let text = hasCopiedLink ? "Link copied" : "Copy the \(meeting.service) link"
                        Button { model.copyLink(meeting); hasCopiedLink = true } label: { line("link", text).frame(minHeight: 24) }
                            .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 6))
                            .help(meeting.url.absoluteString)
                    }
                    if model.canSkip(event) {
                        let isSkipped = model.isSkipped(event)
                        Button { model.skip(event, !isSkipped) } label: { line(isSkipped ? "bell.slash" : "bell", isSkipped ? "Announce again" : "Do not announce").frame(minHeight: 24) }
                            .buttonStyle(ChipStyle(fill: .clear, hover: Theme.raised, radius: 6))
                            .help(isSkipped ? "Shows it beside the camera again" : "Leaves it out beside the camera")
                    }
                    ForEach(Array(EventGuest.lines(others).enumerated()), id: \.offset) { index, guests in
                        line(index == 0 ? "person.2" : nil, guests)
                    }
                    if let notes { line("text.alignleft", EventNotes.linked(notes)).textSelection(.enabled) }
                }
            }
            HStack(spacing: 6) { actions }.frame(height: 24)
        }
    }

    private var time: String { event.when(seenFrom: model.selectedDay, calendar: model.calendar) }
    /// Everybody, unless a line of its own already says what you answered.
    private var others: [EventGuest] { answer == nil ? event.guests : event.guests.filter { $0.name != "You" } }
    private var answer: String? {
        switch event.answer {
        case .some(.none): "You have not answered yet"
        case .maybe: "You said maybe"
        case .no: "You declined"
        default: nil
        }
    }
    private var notes: String? { event.notes.map(EventNotes.plain).flatMap { $0.isEmpty ? nil : $0 } }

    @ViewBuilder
    private var actions: some View {
        if late == .asking {
            Text("Late by").font(.islandCaption).foregroundStyle(Theme.secondary)
            ForEach([5, 10, 20], id: \.self) { minutes in
                chip("\(minutes)", label: "Copy a text that you are \(minutes) minutes late") {
                    model.copyLate(event, minutes: minutes)
                    late = .copied
                }
            }
            Text("min").font(.islandCaption).foregroundStyle(Theme.secondary)
        } else {
            if let meeting = event.meeting, event.end > model.now {
                chip("Join", label: "Join on \(meeting.service)") { model.join(event) }
            }
            // macOS lets no other app answer an invitation.
            if event.isUnanswered, event.end > model.now { chip("Answer", label: "Answer in Calendar") { CalendarLinks.open(event) } }
            if event.canBeLate(at: model.now) {
                chip(late == .copied ? "Text copied" : "Running late", label: "Copy a text that you are running late") { late = .asking }
            }
            Spacer(minLength: 0)
            IconButton(symbol: "arrow.up.forward.square", label: "Open in Calendar") { CalendarLinks.open(event) }
        }
    }

    private func chip(_ title: String, label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.islandCaption).fixedSize().padding(.horizontal, 9).frame(height: 24) }
            .buttonStyle(ChipStyle())
            .help(label)
            .accessibilityLabel(label)
    }

    private func line(_ symbol: String?, _ text: String) -> some View { line(symbol, AttributedString(text)) }

    private func line(_ symbol: String?, _ text: AttributedString) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol ?? "circle").font(.system(size: 10, weight: .semibold)).opacity(symbol == nil ? 0 : 1).frame(width: 14)
                .foregroundStyle(Theme.secondary).accessibilityHidden(true)
            Text(text).font(.islandBody).foregroundStyle(Theme.primary).tint(Theme.blue).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
    }
}
