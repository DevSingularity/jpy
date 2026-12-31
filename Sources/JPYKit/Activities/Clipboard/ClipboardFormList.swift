import SwiftUI

/// The other ways to paste what is chosen, each with what comes out.
struct ClipboardFormList: View {
    let model: ClipboardModel
    let paster: Paster

    private struct Shown: Equatable {
        let id: ClipboardItem.ID?
        let place: Int
    }

    var body: some View {
        let forms = model.forms, place = model.finder.actionIndex
        VStack(spacing: 8) {
            Tile(padding: 0) {
                ScrollViewReader { proxy in
                    FadingScroll {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(forms.indices, id: \.self) { index in
                                ActionRow(title: forms[index].title, isSelected: index == place) {
                                    model.finder.actionIndex = index
                                    model.perform(.use, with: paster)
                                }
                                .id(index)
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: place, initial: true) { _, place in
                        proxy.scrollTo(place)
                        // The keyboard stays in the search field, so VoiceOver would not hear the list move.
                        if forms.indices.contains(place) { AccessibilityNotification.Announcement(forms[place].title).post() }
                    }
                }
            }
            if forms.indices.contains(place) {
                Tile {
                    FadingScroll {
                        Text(forms[place].text.prefix(2000)).font(.islandBody).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .frame(height: 120)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Other ways to paste")
        .translates()
        .task(id: Shown(id: model.finder.subject?.id, place: place)) { await model.translateShown() }
    }
}
