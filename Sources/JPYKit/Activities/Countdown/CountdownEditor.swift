import SwiftUI

/// Adds or changes a date on the tile. The line under the field always says what will be saved.
struct CountdownEditor: View {
    @Bindable var model: CountdownModel
    let state: NotchState
    let size: ActivitySize
    @FocusState private var isFocused: Bool
    @State private var showsCalendar = false
    @State private var isHolding = false

    private var draft: CountdownDraft { model.draft ?? CountdownDraft() }
    private var result: CountdownItem? { draft.item(today: model.today, locale: model.locale) }

    var body: some View {
        let result = result
        VStack(alignment: .leading, spacing: 6) {
            field(result)
            HStack(spacing: 6) {
                dateButton
                Text(reading(result)).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 0)
                if size == .half { countsUpToggle(result) }
            }
            .frame(height: 24)
            if size == .full {
                HStack(spacing: 20) { icons(result); tints; Spacer(minLength: 0) }.frame(height: 26)
                HStack(spacing: 6) { repeatsToggle(result); countsUpToggle(result) }.frame(height: 24)
            } else {
                icons(result).frame(height: 24)
                HStack(spacing: 0) { tints; Spacer(minLength: 4); repeatsToggle(result) }.frame(height: 24)
            }
        }
        .onAppear { isFocused = true }
        .onChange(of: isFocused || showsCalendar) { _, busy in hold(busy) }
        .onDisappear { hold(false) }
    }

    private func field(_ result: CountdownItem?) -> some View {
        HStack(spacing: 6) {
            CountdownGlyph(icon: result?.icon ?? draft.pickedIcon ?? CountdownIcon.standard, tint: draft.tint.color)
            TextField(draft.original == nil ? "Lisbon 14 March" : "Name", text: binding(\.text))
                .textFieldStyle(.plain)
                .font(.islandTitle)
                .focused($isFocused)
                .onSubmit(model.commitDraft)
                .accessibilityLabel(draft.original == nil ? "Name and date" : "Name")
                .easyToClick { isFocused = true }
            if let original = draft.original {
                IconButton(symbol: "trash", label: "Delete \(original.title)") { model.delete(original.id) }
            }
            IconButton(symbol: "xmark", label: "Cancel") { model.draft = nil }
            IconButton(symbol: "checkmark", label: "Save", tint: result == nil ? Theme.tertiary : Theme.yellow, isProminent: result != nil, action: model.commitDraft)
                .disabled(result == nil)
        }
        .padding(.leading, 8)
        .frame(height: 28)
        .background(Theme.raised, in: .rect(cornerRadius: 13, style: .circular))
        .overlay { RoundedRectangle(cornerRadius: 13, style: .circular).strokeBorder(isFocused ? Theme.yellow.opacity(0.6) : .clear, lineWidth: 1) }
    }

    private var dateButton: some View {
        let day = draft.day(today: model.today, locale: model.locale)
        return Button { showsCalendar.toggle() } label: {
            Label(day.map { $0.text(today: model.today, locale: model.locale) } ?? "Pick a date", systemImage: "calendar")
        }
        .buttonStyle(CountdownChipStyle(isOn: showsCalendar))
        .popover(isPresented: $showsCalendar, arrowEdge: .bottom) {
            DatePicker("Date", selection: dateBinding(day), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .padding(12)
        }
    }

    private func reading(_ result: CountdownItem?) -> String {
        if let result { return "\(model.count(result).text), \(result.title)" }
        return draft.day(today: model.today, locale: model.locale) == nil ? "Type a name and a date" : "Now give it a name"
    }

    private func icons(_ result: CountdownItem?) -> some View {
        HStack(spacing: 0) {
            ForEach(CountdownIcon.choices, id: \.self) { icon in
                Button { model.draft?.pickedIcon = icon } label: { CountdownGlyph(icon: icon, tint: Theme.primary, side: 20) }
                    .buttonStyle(CountdownChipStyle(isOn: result?.icon == icon, isSquare: true))
                    .accessibilityAddTraits(result?.icon == icon ? .isSelected : [])
                    .accessibilityLabel(CountdownIcon.name(of: icon))
                    .help(CountdownIcon.name(of: icon))
            }
            Button {
                isFocused = true
                NSApp.orderFrontCharacterPalette(nil)
            } label: { CountdownGlyph(icon: "face.smiling", tint: Theme.primary, side: 20) }
                .buttonStyle(CountdownChipStyle(isOn: result.map { CountdownIcon.isEmoji($0.icon) } ?? false, isSquare: true))
                .accessibilityLabel("Choose an emoji")
                .help("Choose an emoji. You can also type one before the name.")
        }
    }

    private var tints: some View {
        HStack(spacing: 0) {
            ForEach(CountdownTint.allCases, id: \.self) { tint in
                Button { model.draft?.tint = tint } label: {
                    Circle().fill(tint.color).frame(width: 12, height: 12)
                        .overlay { if draft.tint == tint { Circle().strokeBorder(Theme.primary, lineWidth: 1.5).padding(-3) } }
                        .frame(width: 24, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(tint.rawValue.capitalized)
                .accessibilityLabel(tint.rawValue.capitalized)
                .accessibilityAddTraits(draft.tint == tint ? .isSelected : [])
            }
        }
    }

    private func repeatsToggle(_ result: CountdownItem?) -> some View {
        let isOn = result?.repeats ?? draft.pickedRepeats ?? false
        return Button("Every year") { model.draft?.pickedRepeats = !isOn }
            .buttonStyle(CountdownChipStyle(isOn: isOn))
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder
    private func countsUpToggle(_ result: CountdownItem?) -> some View {
        if let result, !result.repeats, result.day <= model.today {
            Button("Count up") { model.draft?.pickedCountsUp = !result.countsUp }
                .buttonStyle(CountdownChipStyle(isOn: result.countsUp))
                .accessibilityAddTraits(result.countsUp ? .isSelected : [])
        }
    }

    private func binding<Value>(_ path: WritableKeyPath<CountdownDraft, Value>) -> Binding<Value> {
        Binding { draft[keyPath: path] } set: { model.draft?[keyPath: path] = $0 }
    }

    private func dateBinding(_ day: WallDay?) -> Binding<Date> {
        Binding { (day ?? model.today).start(in: model.zone) } set: { model.draft?.pickedDay = WallDay($0, in: model.zone) }
    }

    private func hold(_ on: Bool) {
        guard on != isHolding else { return }
        isHolding = on
        state.holds = max(0, state.holds + (on ? 1 : -1))
    }
}

struct CountdownChipStyle: ButtonStyle {
    var isOn = false
    var isSquare = false

    func makeBody(configuration: Configuration) -> some View { Chrome(style: self, configuration: configuration) }

    private struct Chrome: View {
        let style: CountdownChipStyle
        let configuration: Configuration
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.islandCaption)
                .foregroundStyle(Theme.primary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, style.isSquare ? 0 : 10)
                .frame(width: style.isSquare ? 26 : nil, height: 24)
                .background(style.isOn || isHovering ? Theme.raisedHover : style.isSquare ? .clear : Theme.raised, in: .rect(cornerRadius: 8, style: .continuous))
                .overlay { if style.isOn, !style.isSquare { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.yellow, lineWidth: 1) } }
                .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 8, style: .continuous))
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { isHovering = $0 }
        }
    }
}
