import SwiftUI

/// Full size: every clock, all moved by one slider.
struct ClocksListView: View {
    let model: ClocksModel

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ClockTime(entry: model.localEntry, font: .islandValue)
                Text(model.home.displayName).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 12)
                if let message = model.places.lazy.compactMap(model.headsUp).first {
                    Text(message.replacingOccurrences(of: ". ", with: ".\n")).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.trailing).help(message)
                }
                IconButton(symbol: "calendar.badge.clock", label: "Show planner") { model.fullViewForNow = .planner }
                IconButton(symbol: "plus", label: "Add city", action: model.beginAdding)
            }
            .tileHeader()
            clocks.frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                DayStepper(model: model).frame(width: PlannerView.labelWidth)
                DayScrubber(model: model)
            }
            .frame(height: DayScrubber.height)
        }
    }

    @ViewBuilder
    private var clocks: some View {
        let entries = model.entries
        if entries.count <= 4 {
            HStack(spacing: 12) {
                ForEach(entries) { entry in
                    if entry.id != entries.first?.id { Rectangle().fill(Theme.raised).frame(width: 1).padding(.vertical, 6) }
                    ClockCard(entry: entry) { model.remove(entry.id) }
                }
            }
        } else {
            FadingScroll(bleeds: true) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3), spacing: 2) {
                    ForEach(entries) { entry in ClockCell(entry: entry) { model.remove(entry.id) } }
                }
            }
        }
    }
}

private struct ClockCard: View {
    let entry: ClockEntry
    let remove: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                WorkDot(entry: entry)
                Text(entry.name).font(.islandTitle).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.trailing, isHovering || isFocused ? 24 : 0)
            .frame(height: 18)
            ClockTime(entry: entry, font: .islandValue)
            Text([entry.otherDay, entry.offsetLabel].compactMap { $0 }.joined(separator: ", "))
                .font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .topTrailing) {
            RemoveButton(name: entry.name, action: remove).focused($isFocused).opacity(isHovering || isFocused ? 1 : 0).offset(y: -3)
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }
}

private struct ClockCell: View {
    let entry: ClockEntry
    let remove: () -> Void
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            WorkDot(entry: entry)
            Text(entry.name).font(.islandBody).lineLimit(1)
            Spacer(minLength: 0)
            if let day = entry.otherDay, !isHovering, !isFocused {
                Text(day).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            ClockTime(entry: entry)
        }
        .padding(.trailing, isHovering || isFocused ? 28 : 0)
        .frame(height: 24)
        .accessibilityElement(children: .combine)
        .overlay(alignment: .trailing) {
            RemoveButton(name: entry.name, action: remove).focused($isFocused).opacity(isHovering || isFocused ? 1 : 0)
        }
        .contentShape(.rect)
        .onHover { isHovering = $0 }
    }
}

private struct RemoveButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Theme.secondary)
                .frame(width: 18, height: 18)
                .background(Theme.raisedHover, in: .circle)
                .frame(width: 24, height: 24)
                .contentShape([.interaction, .focusEffect], .circle)
        }
        .buttonStyle(BareButtonStyle())
        .help("Remove \(name)")
        .accessibilityLabel("Remove \(name)")
    }
}
