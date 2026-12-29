import SwiftUI

/// Type an event in one line and see how it was understood before saving.
struct EventComposer: View {
    let model: CalendarModel
    @FocusState private var isFocused: Bool

    private var text: Binding<String> {
        Binding { model.draft?.text ?? "" } set: { text in
            // The field also writes when it takes focus, which must not hide a failure.
            guard text != model.draft?.text else { return }
            model.draft?.text = text
            model.draft?.failure = nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("New event", text: text, prompt: Text(""))
                .textFieldStyle(.plain)
                .font(.islandTitle)
                .focused($isFocused)
                .onSubmit(model.saveDraft)
                .accessibilityLabel("New event")
                // The system draws its own prompt too faint for this surface.
                .background(alignment: .leading) {
                    if model.draft?.text.isEmpty == true {
                        Text("Lunch 1pm tomorrow").font(.islandTitle).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Theme.raised, in: .rect(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(isFocused ? Theme.tertiary : .clear, lineWidth: 1)
                }
            preview.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                Button("Cancel") { model.draft = nil }.buttonStyle(IslandButtonStyle())
                Button("Add", action: model.saveDraft)
                    .buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.red))
                    .disabled(model.parsedDraft == nil || model.draft?.isSaving == true)
            }
        }
        .onAppear { isFocused = true }
    }

    @ViewBuilder
    private var preview: some View {
        if let failure = model.draft?.failure {
            note(failure).foregroundStyle(Theme.red)
        } else if let event = model.parsedDraft {
            HStack(spacing: 8) {
                Capsule().fill(model.destination?.color ?? Theme.secondary).frame(width: 3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title).font(.islandTitle)
                    Text([when(event), model.destination?.title].compactMap { $0 }.joined(separator: " · "))
                        .font(.islandCaption).foregroundStyle(Theme.secondary)
                }
                .lineLimit(1)
            }
            .frame(height: 32)
            .accessibilityElement(children: .combine)
        } else {
            note("Type a title, a day and a time.").foregroundStyle(Theme.secondary)
        }
    }

    private func note(_ text: String) -> some View { Text(text).font(.islandCaption).lineLimit(2) }

    private func when(_ event: NewEvent) -> String {
        let day = model.calendar.startOfDay(for: event.start)
        let name = day == model.today ? "Today"
            : day == DayStrip.shift(model.today, by: 1, calendar: model.calendar) ? "Tomorrow"
            : day.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        return "\(name), \(event.isAllDay ? "all day" : event.start.formatted(date: .omitted, time: .shortened))"
    }
}
