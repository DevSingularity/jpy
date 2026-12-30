import SwiftUI

/// Everything that can be done with the chosen result. Takes the place of the preview.
struct QuickActionList: View {
    let item: QuickItem
    let place: Int
    let model: QuickModel
    let paster: Paster

    var body: some View {
        let groups = model.actions(for: item, pastes: model.isDemo || paster.pastes)
        Tile(padding: 0) {
            ScrollViewReader { proxy in
                FadingScroll {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(groups.indices, id: \.self) { group in
                            let first = groups[..<group].joined().count
                            if group > 0 { ActionRow.line }
                            ForEach(groups[group].indices, id: \.self) { offset in
                                let action = groups[group][offset]
                                ActionRow(title: action.title, detail: action.detail, keys: action.keys, isSelected: first + offset == place) {
                                    model.runAction(first + offset, paster: paster)
                                }
                                .accessibilityLabel(action.detail.isEmpty ? action.title : "\(action.title), \(action.detail)")
                                .id(first + offset)
                            }
                        }
                    }
                    .padding(6)
                }
                .onChange(of: place) { _, place in
                    proxy.scrollTo(place)
                    let all = groups.flatMap { $0 }
                    // The keyboard stays in the search field, so VoiceOver would not hear the list move.
                    if all.indices.contains(place) { AccessibilityNotification.Announcement(all[place].title).post() }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Actions for \(item.title)")
    }
}
