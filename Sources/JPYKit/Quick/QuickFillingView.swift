import SwiftUI

/// What is asked before a link or snippet runs, beside what it becomes.
struct QuickFillingView: View {
    let filling: QuickFilling
    let model: QuickModel
    let paster: Paster

    var body: some View {
        HStack(spacing: Theme.gap) {
            Tile(padding: 6) {
                ScrollViewReader { proxy in
                    FadingScroll {
                        VStack(alignment: .leading, spacing: 0) {
                            if filling.blank.choices.isEmpty { blanks } else { choices }
                        }
                    }
                    .onChange(of: filling.choice) { _, choice in proxy.scrollTo(choice) }
                }
            }
            Tile { preview }.filled().frame(width: 300)
        }
    }

    private var blanks: some View {
        ForEach(filling.blanks) { blank in
            row(isSelected: blank == filling.blank) {
                Text(blank.title).font(.islandTitle).lineLimit(1)
                Spacer(minLength: 8)
                Text(filling.shown(blank) ?? "Empty").font(.islandBody).foregroundStyle(filling.shown(blank) == nil ? Theme.tertiary : Theme.secondary).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(blank == filling.blank ? .isSelected : [])
        }
    }

    @ViewBuilder
    private var choices: some View {
        Text(filling.blank.title).font(.islandCaption).foregroundStyle(Theme.tertiary).padding(.leading, 10).frame(height: 22).accessibilityAddTraits(.isHeader)
        ForEach(filling.choices.indices, id: \.self) { place in
            Button {
                model.moveInFilling(by: place - filling.choice)
                model.fill(paster: paster)
            } label: {
                row(isSelected: place == filling.choice) {
                    Text(filling.choices[place]).font(.islandTitle).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityAddTraits(place == filling.choice ? .isSelected : [])
            .id(place)
        }
        if filling.choices.isEmpty { Text("Nothing in the list matches.").font(.islandBody).foregroundStyle(Theme.secondary).padding(10) }
    }

    private func row(isSelected: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 0, content: content)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(isSelected ? Theme.raisedHover : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                QuickIcon(item: filling.item, size: 20)
                Text(filling.item.title).font(.islandTitle).lineLimit(1)
            }
            FadingScroll {
                Text(text).font(.islandBody).foregroundStyle(Theme.secondary).lineSpacing(2).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private var text: String {
        if filling.isKeyword {
            return filling.text.isEmpty ? "Type a short word, such as \(filling.item.title.prefix(1).lowercased()). Leave it empty to have none." : "Type \(filling.text) in Search and \(filling.item.title) comes first."
        }
        return switch filling.item.content {
        case .snippet(let snippet): model.preview(snippet)
        case .link(let link, _): model.preview(link)
        case .script(let script): script.summary ?? "Search passes this to the script."
        default: ""
        }
    }
}
