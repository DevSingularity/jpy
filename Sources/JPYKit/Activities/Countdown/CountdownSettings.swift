import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct CountdownSettings: View {
    let model: CountdownModel
    @Bindable var preferences: Preferences
    @State private var draft = CountdownDraft()

    private var options: Binding<CountdownOptions> { $preferences.values.countdownOptions }

    var body: some View {
        Section {
            if let message = model.loadError {
                LabeledContent(message) { Button("Try again", action: model.retry) }
            }
            ForEach(all) { ItemEditor(model: model, item: $0) }
            TextField("Add a date", text: $draft.text, prompt: Text("Lisbon 14 March"))
                .onSubmit { if model.commit(draft) { draft = CountdownDraft() } }
                .disabled(model.loadError != nil)
            if draft.text.trimmed != nil { Text(reading).foregroundStyle(.secondary) }
            if let deleted = model.deleted {
                LabeledContent("Deleted \(deleted.item.title)") { Button("Undo", action: model.undoDelete) }
            }
            if let error = model.saveError { Caution(error, isError: true) }
        } header: { Text("Dates") } footer: {
            SectionNote("Also \"Launch in 3 weeks\" or \"No sugar since 1 May\". A first emoji becomes the icon.")
        }
        .onAppear { model.load() }
        Section {
            Picker("Count in", selection: options.style) {
                Text("Days").tag(CountdownOptions.Style.days)
                Text("Weeks and days").tag(CountdownOptions.Style.weeks)
                Text("Weekdays only").tag(CountdownOptions.Style.weekdays)
            }
            Toggle(isOn: options.remindsDayBefore) {
                Text("Remind me the day before")
                Text("In the notch at 9 in the morning, and again on the day itself.")
            }
            Picker("What shows while closed", selection: options.closed) {
                Text("The next date").tag(ClosedCountdown.next)
                ForEach(model.items) { Text($0.title).tag(ClosedCountdown.item($0.id)) }
                Divider()
                Text("Month passed").tag(ClosedCountdown.month)
                Text("Year passed").tag(ClosedCountdown.year)
            }
        }
        MoreSettings {
            Section {
                Toggle("Hours on the last day", isOn: options.hoursOnLastDay)
                Picker("Order", selection: options.sort) {
                    Text("Nearest first").tag(CountdownOptions.Sort.date)
                    Text("By hand").tag(CountdownOptions.Sort.hand)
                }
                Toggle(isOn: options.keepsPast) {
                    Text("Keep dates that are over")
                    Text("Otherwise they leave the tile a day later, but stay in the list.")
                }
                Picker(selection: page) {
                    Text("Your dates").tag(CountdownOptions.Page.dates)
                    Text("Time passed").tag(CountdownOptions.Page.passed)
                } label: {
                    Text("Tile opens with")
                    Text("Time passed is how much of the day, week, month and year is gone.")
                }
            }
        }
    }

    /// In the order of the tile, then what the tile leaves out.
    private var all: [CountdownItem] {
        let shown = model.shown
        return shown + model.items.filter { item in !shown.contains { $0.id == item.id } }
    }

    private var reading: String {
        guard let item = draft.item(today: model.today, locale: model.locale) else { return "Add a name and a date, then press Return." }
        return "\(item.title), \(model.count(item).text), \(model.detail(item)). Press Return to add."
    }

    private var page: Binding<CountdownOptions.Page> {
        Binding { model.options.page } set: {
            model.options.page = $0
            model.pageForNow = nil
        }
    }
}

private struct ItemEditor: View {
    let model: CountdownModel
    let item: CountdownItem

    var body: some View {
        DisclosureGroup {
            TextField("Name", text: Binding { item.title } set: { title in if title.trimmed != nil { change { $0.title = title } } })
            DatePicker("Date", selection: date, displayedComponents: .date)
            Toggle("Every year", isOn: Binding { item.repeats } set: { on in change { $0.repeats = on; if on { $0.countsUp = false } } })
            if !item.repeats {
                Toggle("Count up from this day", isOn: Binding { item.countsUp } set: { on in change { $0.countsUp = on } })
            }
            Picker("Icon", selection: Binding { item.icon } set: { icon in change { $0.icon = icon } }) {
                if !CountdownIcon.choices.contains(item.icon) { Text(item.icon).tag(item.icon) }
                ForEach(CountdownIcon.choices, id: \.self) { Label(CountdownIcon.name(of: $0), systemImage: $0).tag($0) }
            }
            Picker("Colour", selection: Binding { item.tint } set: { tint in change { $0.tint = tint } }) {
                ForEach(CountdownTint.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
            }
        } label: {
            HStack {
                CountdownGlyph(icon: item.icon, tint: item.tint.color).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(item.title).lineLimit(1)
                    Text("\(model.count(item).text), \(model.detail(item))").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                button("Move \(item.title) up", "chevron.up") { model.move(item.id, by: -1) }
                    .disabled(!canMove || item.id == model.shown.first?.id)
                button("Move \(item.title) down", "chevron.down") { model.move(item.id, by: 1) }
                    .disabled(!canMove || item.id == model.shown.last?.id)
                button("Delete \(item.title)", "minus.circle") { model.delete(item.id) }
            }
        }
    }

    private var canMove: Bool { model.shown.contains { $0.id == item.id } }

    private var date: Binding<Date> {
        Binding { item.day.start(in: model.zone) } set: { date in
            change { item in
                item.day = WallDay(date, in: model.zone)
                item.countsYears = item.day < model.today
                item.added = min(item.added, model.today)
            }
        }
    }

    private func change(_ edit: (inout CountdownItem) -> Void) {
        var changed = item
        edit(&changed)
        model.update(changed)
    }

    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: symbol, action: action).labelStyle(.iconOnly).buttonStyle(.borderless).help(title)
    }
}
