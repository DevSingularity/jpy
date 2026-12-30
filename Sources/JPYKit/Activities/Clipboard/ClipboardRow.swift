import SwiftUI

/// Icon, title, detail, shortcut. The order never changes.
struct ClipboardRow: View {
    let item: ClipboardItem
    let index: Int
    let isSelected: Bool
    let model: ClipboardModel
    let paster: Paster
    @State private var hovering = false

    private var isCompact: Bool { model.options.rows == .compact }

    var body: some View {
        HStack(spacing: 10) {
            ClipboardIcon(item: item, model: model, side: isCompact ? 20 : 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.islandTitle).foregroundStyle(Theme.primary).lineLimit(1)
                if !isCompact { Text(detail).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if isCompact { Text(item.shortTime).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize() }
            if item.isPinned {
                Image(systemName: "pin.fill").font(.islandCaption).foregroundStyle(Theme.cyan)
            }
            if model.finder.isMarking, isAmongChosen {
                Image(systemName: "checkmark.circle.fill").font(.islandBody).foregroundStyle(Theme.cyan)
            } else if index < 9 { KeyCap("⌘\(index + 1)") }
        }
        .padding(.horizontal, 10)
        .frame(height: isCompact ? 28 : 40)
        .background(fill, in: .rect(cornerRadius: 10, style: .continuous))
        .overlay {
            ClipboardPointer(item: item, model: model, press: press) { clicks, _ in
                if clicks == 2, model.finder.chosenIDs.isEmpty { model.paste(item, with: paster) }
            } menu: { _ in model.menu(for: item, paster: paster, isInBrowser: true) }
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.spokenLabel)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.paste(item, with: paster) }
        .accessibilityAction(named: item.isPinned ? "Unpin" : "Pin") { model.togglePin(item) }
        .accessibilityAction(named: "Choose with others") { model.finder.toggle(at: index) }
        .accessibilityAction(named: "Delete") { model.delete(item) }
        .accessibilityAction(named: "Actions") { model.finder.select(at: index); model.perform(.actions, with: paster) }
    }

    private var isAmongChosen: Bool { model.finder.chosenIDs.contains(item.id) }
    private var isChosen: Bool { isSelected || isAmongChosen }

    private func press(_ modifiers: NSEvent.ModifierFlags) {
        model.finder.showPreview()
        if modifiers.contains(.command) { model.finder.toggle(at: index) }
        else if modifiers.contains(.shift) { model.finder.choose(to: index) }
        else { model.finder.select(at: index) }
    }

    private var fill: Color { isSelected || isAmongChosen && !model.finder.isMarking ? Theme.raisedHover : hovering ? Theme.raised : .clear }
    private var detail: String { "\(item.source.name), \(item.shortTime)" }
}

struct KeyCap: View {
    let keys: String
    init(_ keys: String) { self.keys = keys }

    var body: some View {
        Text(keys)
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Theme.raised, in: .rect(cornerRadius: 5, style: .continuous))
    }
}

extension ClipboardItem {
    var shortTime: String {
        Calendar.current.isDateInToday(date) || Calendar.current.isDateInYesterday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.day().month(.abbreviated))
    }

    var spokenLabel: String {
        "\(title), \(kindName) from \(source.name), \(date.formatted(date: .abbreviated, time: .shortened))\(isPinned ? ", pinned" : "")"
    }
}
