import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Always icon, title, detail, shortcut.
struct QuickRow: View {
    let item: QuickItem
    let number: Int?
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                QuickIcon(item: item, size: 24)
                Text(item.title).font(.islandTitle).foregroundStyle(Theme.primary).lineLimit(1).layoutPriority(1)
                if let detail = item.detail {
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
        .accessibilityLabel([item.title, item.detail].compactMap { $0 }.joined(separator: ", "))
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
                Image(nsImage: AppIcons.icon(app.path)).resizable().interpolation(.high)
            case .command(.window(let action)):
                WindowDiagram(action: action, size: CGSize(width: size, height: (size * 0.67).rounded()), fill: AnyShapeStyle(ActivityID.windows.tint))
            case .command(.open(let activity)): symbol(activity.symbol, activity.tint)
            case .command(let command): symbol(command.symbol, Theme.primary)
            case .snippet: symbol("text.quote", Theme.yellow)
            case .answer(let answer): symbol(answer.symbol, Theme.green)
            case .action(let action): symbol(action.activity.symbol, action.activity.tint)
            case .file(let file): Image(nsImage: AppIcons.icon(for: file)).resizable().interpolation(.high)
            case .link: symbol("magnifyingglass", Theme.blue)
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

/// macOS builds an icon on first use, so keep the ones already seen.
@MainActor
enum AppIcons {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        return cache
    }()

    /// By type, because a file's own icon can mean reading the file.
    static func icon(for file: FileEntry) -> NSImage {
        let type = file.isFolder ? .folder : UTType(filenameExtension: (file.path as NSString).pathExtension) ?? .data
        let key = "type:\(type.identifier)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let icon = NSWorkspace.shared.icon(for: type)
        cache.setObject(icon, forKey: key)
        return icon
    }

    static func icon(_ path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(icon, forKey: path as NSString)
        return icon
    }
}
