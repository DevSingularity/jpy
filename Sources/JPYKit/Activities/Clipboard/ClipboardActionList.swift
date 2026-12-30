import SwiftUI

/// Everything that can be done with the selected copy. Takes the place of the preview.
struct ClipboardActionList: View {
    let item: ClipboardItem
    let model: ClipboardModel
    let paster: Paster

    var body: some View {
        let groups = model.actions(for: item), recent = model.recentDeletes
        let count = groups.joined().count
        Tile(padding: 0) {
            ScrollViewReader { proxy in
                FadingScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups.indices, id: \.self) { group in
                            let first = groups[..<group].joined().count
                            if group > 0 { line }
                            ForEach(groups[group].indices, id: \.self) { row(groups[group][$0], at: first + $0) }
                        }
                        if !recent.isEmpty { line }
                        ForEach(recent.indices, id: \.self) { offset in
                            row(recent[offset].action, at: count + offset, detail: recent[offset].count.formatted(),
                                spoken: "\(recent[offset].count) \(recent[offset].count == 1 ? "copy" : "copies")")
                        }
                    }
                    .padding(6)
                }
                .onChange(of: model.finder.actionIndex) { _, index in
                    proxy.scrollTo(index)
                    let all = groups.flatMap { $0 } + recent.map(\.action)
                    // The keyboard stays in the search field, so VoiceOver would not hear the list move.
                    if all.indices.contains(index) { AccessibilityNotification.Announcement(all[index].title).post() }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(item.title)")
    }

    private var line: some View {
        Rectangle().fill(Theme.raised).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
    }

    private func row(_ action: ClipboardAction, at index: Int, detail: String = "", spoken: String = "") -> some View {
        ClipboardActionRow(action: action, detail: detail, isSelected: index == model.finder.actionIndex) {
            model.finder.actionIndex = index
            model.perform(.use, with: paster)
        }
        .accessibilityLabel(spoken.isEmpty ? action.title : "\(action.title), \(spoken)")
        .id(index)
    }
}

private struct ClipboardActionRow: View {
    let action: ClipboardAction
    let detail: String
    let isSelected: Bool
    let run: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Text(action.title).font(.islandBody).lineLimit(1)
                Spacer(minLength: 4)
                if !detail.isEmpty { Text(detail).font(.islandCaption).foregroundStyle(Theme.secondary) }
                if !action.keys.isEmpty { KeyCap(action.keys) }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(isSelected ? Theme.raisedHover : hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
