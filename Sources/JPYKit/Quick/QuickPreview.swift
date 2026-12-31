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
                WindowDiagram(action: action, size: CGSize(width: 134, height: 84), fill: AnyShapeStyle(Theme.lit(ActivityID.windows.tint))).accessibilityHidden(true)
            }
        case .command(let command):
            centred(title: model.question ?? command.title, note: model.question == nil ? model.result ?? command.summary : "Press Return again to \(command.verb.lowercased()). \(command.summary)") { QuickIcon(item: item, size: 72) }
        case .action(let action):
            centred(title: action.title, note: action.summary) { QuickIcon(item: item, size: 72) }
        case .file(let file):
            centred(title: file.name, note: [file.folder, file.lastUsed.map { "Opened \($0.formatted(date: .abbreviated, time: .omitted))" }, model.onlyReveals(item) ? "Can run something, so Search does not open it." : nil].compactMap { $0 }.joined(separator: "\n")) {
                QuickIcon(item: item, size: 88)
            }
        case .picture(let picture, _):
            if let clipboard = model.clipboard {
                VStack(alignment: .leading, spacing: 8) {
                    ClipboardPicture(item: picture, model: clipboard, size: .preview).clipShape(.rect(cornerRadius: 6, style: .continuous))
                    Text(picture.found ?? "").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .link(let link, let query):
            centred(title: model.question ?? item.title, note: model.question == nil ? Self.note(link, query, model) : "Press Return again.") { QuickIcon(item: item, size: 72) }
        case .emoji(let emoji):
            centred(title: emoji.name, note: emoji.code) { QuickIcon(item: item, size: 96) }
        case .event(let event):
            centred(title: event.event.title, note: [event.when, event.event.meeting?.service].compactMap { $0 }.joined(separator: "\n")) { QuickIcon(item: item, size: 72) }
        case .task(let task, let due):
            centred(title: task.title, note: [due, task.source.title].compactMap { $0 }.joined(separator: "\n")) { QuickIcon(item: item, size: 72) }
        case .script(let script):
            centred(title: model.question ?? script.title, note: model.question == nil ? model.result ?? script.summary ?? script.package ?? (script.path as NSString).abbreviatingWithTildeInPath : "Press Return again to run it.") { QuickIcon(item: item, size: 72) }
        case .shortcut(let shortcut):
            centred(title: model.question ?? shortcut.name, note: model.question != nil ? "Press Return again to run it." : model.isRunning(item) ? "Running. Press Return to stop it." : "Runs in the background. The notch says when it is done.") { QuickIcon(item: item, size: 88) }
        case .snippet(let snippet): text(snippet)
        case .answer(let answer) where !answer.isResult:
            centred(title: answer.result, note: answer.note ?? answer.question) { QuickIcon(item: item, size: 72) }
        case .note(let note): reading(note.title, note.excerpt)
        case .answer(let answer): result(answer)
        }
    }

    private func centred(title: String, note: String, @ViewBuilder art: () -> some View) -> some View {
        VStack(spacing: 0) {
            art().frame(height: 92)
            Text(title).font(.islandTitle).lineLimit(3).truncationMode(.middle).padding(.top, 14)
            Text(note).font(.islandCaption).lineLimit(5).foregroundStyle(Theme.secondary).padding(.top, 4)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func note(_ link: QuickLink, _ query: String, _ model: QuickModel) -> String {
        if link.sendsCopy, !query.isEmpty || link.blanks.isEmpty { return "\(model.preview(link, query))\nWith what you copied." }
        if link.isFile { return [link.address, link.app.map { "Opens in \($0)." }].compactMap { $0 }.joined(separator: "\n") }
        if link.opensApp { return "Opens another app, not a website." }
        if query.isEmpty, !link.isOnlyQuery, link.takesQuery { return "Return asks for \(link.blanks.map { $0.title.lowercased() }.formatted(.list(type: .and)))." }
        guard query.isEmpty, link.takesQuery, !link.keyword.isEmpty else { return link.url(for: "")?.host() ?? link.address }
        return "Type \(link.keyword) and what to look for."
    }

    private func text(_ snippet: Snippet) -> some View { reading(snippet.name, model.preview(snippet)) }

    @ViewBuilder
    private func result(_ answer: QuickAnswer) -> some View {
        if let picture = answer.picture.flatMap(NSImage.init(data:)) {
            VStack(alignment: .leading, spacing: 8) {
                Image(nsImage: picture).resizable().interpolation(.none).scaledToFit().clipShape(.rect(cornerRadius: 6, style: .continuous)).accessibilityLabel("QR code")
                Text(answer.question).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(3).truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if answer.isLong { reading(answer.question, answer.copy) } else { number(answer) }
    }

    private func reading(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.islandTitle)
            FadingScroll {
                Text(text).font(.islandBody).foregroundStyle(Theme.secondary).lineSpacing(2).frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func number(_ answer: QuickAnswer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(answer.question).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(3)
            Text(answer.result).font(.islandHero).lineLimit(2).minimumScaleFactor(0.5)
            if let note = answer.note { Text(note).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(5) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
