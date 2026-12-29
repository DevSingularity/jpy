import SwiftUI

/// The right side: what the selected result is, before you run it.
struct QuickPreview: View {
    let item: QuickItem
    let model: QuickModel

    var body: some View {
        switch item.content {
        case .app(let app):
            centred(title: app.name, note: [app.version.map { "Version \($0)" }, app.folder].compactMap { $0 }.joined(separator: ", ")) {
                QuickIcon(item: item, size: 88)
            }
        case .command(.window(let action)):
            centred(title: item.title, note: action.summary) {
                WindowDiagram(action: action, size: CGSize(width: 134, height: 84), fill: AnyShapeStyle(Theme.lit(ActivityID.windows.tint)))
            }
        case .command(let command):
            centred(title: command.title, note: command.summary) { QuickIcon(item: item, size: 72) }
        case .snippet(let snippet): text(snippet)
        case .answer(let answer): result(answer)
        }
    }

    private func centred(title: String, note: String, @ViewBuilder art: () -> some View) -> some View {
        VStack(spacing: 0) {
            art().frame(height: 92)
            Text(title).font(.islandTitle).padding(.top, 14)
            Text(note).font(.islandCaption).foregroundStyle(Theme.secondary).padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func text(_ snippet: Snippet) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(snippet.name).font(.islandTitle)
            Text(model.preview(snippet))
                .font(.islandBody)
                .foregroundStyle(Theme.secondary)
                .lineSpacing(2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
    }

    private func result(_ answer: QuickAnswer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(answer.question).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(3)
            Text(answer.result).font(.islandHero).lineLimit(2).minimumScaleFactor(0.5)
            if let note = answer.note { Text(note).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
