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
                        if let table = model.shownTable {
                            PictureTableView(table: table)
                        } else {
                            Text(forms[place].text.prefix(2000)).font(.islandBody).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                    }
                }
                .frame(height: 120)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Other ways to paste")
        .translates()
        .task(id: Shown(id: model.finder.subject?.id, place: place)) {
            await model.readTableShown()
            await model.translateShown()
        }
    }
}

/// The start of a table, as it will be pasted.
private struct PictureTableView: View {
    let table: PictureTable

    var body: some View {
        let shown = table.rows.prefix(20), columns = min(table.rows[0].count, 6)
        VStack(alignment: .leading, spacing: 6) {
            Text(size).font(.islandCaption).foregroundStyle(Theme.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                ForEach(shown.indices, id: \.self) { row in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { column in
                            Text(PictureTable.held(shown[row][column])).font(.islandBody).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var size: String {
        "\(table.rows.count) rows, \(table.rows[0].count) columns" + (table.holdsFormulas ? ". The ' keeps a formula from running." : "")
    }
}
