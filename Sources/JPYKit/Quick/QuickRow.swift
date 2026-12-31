import SwiftUI

/// Always icon, title, detail, shortcut.
struct QuickRow: View {
    let item: QuickItem
    let number: Int?
    let isSelected: Bool
    var title: String?
    var detail: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                QuickIcon(item: item, size: 24)
                Text(title ?? item.title).font(.islandTitle).foregroundStyle(Theme.primary).lineLimit(1).layoutPriority(1)
                if let detail {
                    Text(detail).font(.islandCaption).foregroundStyle(isSelected ? Theme.secondary : Theme.tertiary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if let number { KeyCap("⌘\(number)").fixedSize() }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(isSelected ? Theme.raisedHover : hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { hovering = $0 }
        .accessibilityLabel([title ?? item.title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct QuickIcon: View {
    let item: QuickItem
    let size: CGFloat

    var body: some View {
        Group {
            switch item.content {
            case .app(let app):
                AppIconImage(source: .app(app.path), size: size > 24 ? .preview : .row)
            case .command(.window(let action)):
                WindowDiagram(action: action, size: CGSize(width: size, height: (size * 0.67).rounded()), fill: AnyShapeStyle(ActivityID.windows.tint)).accessibilityHidden(true)
            case .command(.quit(let app)), .command(.restart(let app)): AppIconImage(source: .app(app.path), size: size > 24 ? .preview : .row)
            case .command(.open(let activity, _)): symbol(activity.symbol, activity.tint)
            case .command(.act(let action)): symbol(action.symbol, action.activity.tint)
            case .command(let command): symbol(command.symbol, command.isAboutScenes ? ActivityID.windows.tint : Theme.primary)
            case .event(let event): symbol(event.joins ? GlobalAction.join.symbol : ActivityID.calendar.symbol, ActivityID.calendar.tint)
            case .task: symbol(ActivityID.tasks.symbol, ActivityID.tasks.tint)
            case .snippet: symbol("text.quote", Theme.yellow)
            case .answer(let answer): symbol(answer.symbol, Theme.green)
            case .script(let script):
                if let emoji = script.emoji { Text(emoji).font(.system(size: size * 0.75)).fixedSize() } else { symbol(QuickKind.scripts.symbol, Theme.green) }
            case .action(let action): symbol(action.activity.symbol, action.activity.tint)
            case .file(let file): AppIconImage(source: AppIcons.source(for: file), size: size > 24 ? .preview : .row)
            case .shortcut: AppIconImage(source: .app(AppleShortcut.app), size: size > 24 ? .preview : .row)
            case .note: symbol(ActivityID.notes.symbol, ActivityID.notes.tint)
            case .picture: symbol(QuickKind.pictures.symbol, ActivityID.clipboard.tint)
            case .link(let link, _): symbol(link.isSearch ? "magnifyingglass" : link.isFile ? "folder.fill" : "link", Theme.blue)
            case .emoji(let emoji): Text(emoji.text).font(.system(size: size * 0.75)).foregroundStyle(Theme.primary).fixedSize()
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func symbol(_ name: String, _ tint: Color) -> some View {
        Image(systemName: name).symbolRenderingMode(.monochrome).font(.system(size: size * 0.58, weight: .semibold)).foregroundStyle(tint)
    }
}
