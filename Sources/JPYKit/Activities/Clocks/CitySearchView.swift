import SwiftUI

struct CitySearchView: View {
    @Bindable var model: ClocksModel
    let state: NotchState
    let size: ActivitySize
    @FocusState private var isFocused: Bool
    @State private var isHolding = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary)
                TextField("City, country or time zone", text: $model.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.primary)
                    .focused($isFocused)
                    .onSubmit { if let first = model.searchResults.first { model.add(first.place) } }
                IconButton(symbol: "xmark", label: "Cancel", action: model.cancelAdding)
            }
            .padding(.leading, 10)
            .frame(height: 28)
            .background(Theme.raised, in: .rect(cornerRadius: 13, style: .circular))
            .overlay { RoundedRectangle(cornerRadius: 13, style: .circular).strokeBorder(isFocused ? Theme.violet.opacity(0.65) : .clear, lineWidth: 1) }
            results.frame(maxHeight: .infinity, alignment: .top)
        }
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { _, focused in hold(focused) }
        .onDisappear { hold(false) }
        .onKeyPress(.escape) { model.cancelAdding(); return .handled }
    }

    @ViewBuilder
    private var results: some View {
        let options = model.searchResults
        if options.isEmpty {
            VStack(spacing: 4) {
                Text("No city found").font(.islandTitle)
                Text("Try a bigger city nearby. You can rename it in Settings.").font(.islandCaption).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: size == .full ? 2 : 1), spacing: 4) {
                ForEach(options.prefix(size == .full ? 6 : 3)) { option in
                    CityResultRow(option: option, timeText: model.previewTime(for: option)) { model.add(option.place) }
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
            .background(isHovering ? Theme.raisedHover : Theme.raised, in: .rect(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Add \(option.city), \(option.region), \(timeText)")
    }
}
