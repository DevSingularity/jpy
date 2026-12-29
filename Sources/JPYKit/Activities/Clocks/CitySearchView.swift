import SwiftUI

struct CitySearchView: View {
    @Bindable var model: ClocksModel
    let state: NotchState
    let size: ActivitySize
    @FocusState private var isFocused: Bool
    @State private var isHolding = false
    /// The keyboard stays in the field, as in Search.
    @State private var picked = 0

    private var options: [ClockZoneOption] { Array(model.searchResults.prefix(size == .full ? 6 : 3)) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                TextField("City, country or time zone", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .focused($isFocused)
                    .accessibilityLabel("City, country or time zone")
                    .onSubmit { if options.indices.contains(picked) { model.add(options[picked].place) } }
                    .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                        guard let next = ArrowStep.index(from: picked, by: press.key, count: options.count) else { return .ignored }
                        picked = next
                        AccessibilityNotification.Announcement(options[next].city).post()
                        return .handled
                    }
                IconButton(symbol: "xmark", label: "Cancel", action: model.cancelAdding)
            }
            .padding(.leading, 12)
            .padding(.trailing, 2)
            .tileField(isFocused: isFocused)
            results.frame(maxHeight: .infinity, alignment: .top)
        }
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in hold(focused) }
        .onDisappear { hold(false) }
        .onChange(of: model.searchQuery) { picked = 0 }
    }

    @ViewBuilder
    private var results: some View {
        if options.isEmpty {
            Notice(symbol: "magnifyingglass", title: "No city found", message: "Try a bigger city nearby.\nYou can rename it in settings.")
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size == .full ? 2 : 1), spacing: 4) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    CityResultRow(option: option, isPicked: index == picked, timeText: model.previewTime(for: option)) { model.add(option.place) }
                }
            }
        }
    }

    private func hold(_ on: Bool) {
        guard on != isHolding else { return }
        isHolding = on
        state.holds = max(0, state.holds + (on ? 1 : -1))
    }
}

private struct CityResultRow: View {
    let option: ClockZoneOption
    let isPicked: Bool
    let timeText: String
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(option.city).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1).layoutPriority(1)
                Text(option.region).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 4)
                Text(timeText).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(isHovering || isPicked ? Theme.raisedHover : Theme.raised, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Add \(option.city), \(option.region), \(timeText)")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}
