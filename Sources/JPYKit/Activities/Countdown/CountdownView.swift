import SwiftUI

struct CountdownView: View {
    let model: CountdownModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile {
            if let message = model.loadError {
                VStack(spacing: 6) {
                    Notice(symbol: "exclamationmark.triangle.fill", title: "Your dates could not be read", message: message)
                    HStack(spacing: 8) {
                        Button("Try again", action: model.retry)
                        Button("Show the file", action: model.showInFinder)
                    }
                    .buttonStyle(IslandButtonStyle())
                }
            } else if model.draft != nil {
                CountdownEditor(model: model, state: state, size: size)
            } else if model.page == .passed {
                TimePassedView(model: model, size: size)
            } else if let hero = model.shown.first {
                dates(hero, others: Array(model.shown.dropFirst()))
            } else {
                VStack(spacing: 0) {
                    if model.deleted != nil { header { EmptyView() } }
                    Notice(symbol: "flag.checkered", title: "Nothing to count down to",
                           message: "Try \"Lisbon 14 March\" or \"Launch in 3 weeks\".", actionTitle: "Add a date", action: model.newDraft)
                }
            }
        }
    }

    @ViewBuilder
    private func dates(_ hero: CountdownItem, others: [CountdownItem]) -> some View {
        if size == .half {
            VStack(alignment: .leading, spacing: 0) {
                header { HeroTitle(model: model, item: hero) }
                if others.isEmpty { Spacer(minLength: 0) }
                HeroCount(model: model, item: hero)
                    .contentShape(.rect)
                    .contextMenu { ItemActions(model: model, item: hero) }
                Spacer(minLength: 0)
                if !others.isEmpty {
                    CountdownList(model: model, items: Array(others.prefix(2)))
                    Spacer(minLength: 0)
                }
            }
        } else {
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    HeroTitle(model: model, item: hero).frame(height: 28)
                    Spacer(minLength: 0)
                    HeroCount(model: model, item: hero, isWide: true)
                    Spacer(minLength: 0)
                }
                .contextMenu { ItemActions(model: model, item: hero) }
                .frame(width: 268, alignment: .leading)
                VStack(spacing: 4) {
                    header {
                        Text(others.isEmpty ? "Add another date to see it here" : "Also counting")
                            .font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    FadingScroll { CountdownList(model: model, items: others) }
                }
            }
        }
    }

    private func header(@ViewBuilder _ title: () -> some View) -> some View {
        HStack(spacing: 0) {
            title()
            Spacer(minLength: 8)
            if let deleted = model.deleted {
                Button("Undo", action: model.undoDelete)
                    .buttonStyle(CountdownChipStyle())
                    .padding(.trailing, 4)
                    .help("Bring back \(deleted.item.title)")
            }
            if let error = model.saveError {
                IconButton(symbol: "exclamationmark.triangle.fill", label: "\(error) Click to try again.", tint: Theme.red, action: model.save)
            }
            IconButton(symbol: "hourglass", label: "Show how much time has passed") { model.pageForNow = .passed }
            IconButton(symbol: "plus", label: "Add a date", action: model.newDraft)
        }
        .frame(height: 28)
    }
}

/// An emoji or a symbol, always in the same square.
struct CountdownGlyph: View {
    let icon: String
    let tint: Color
    var side: CGFloat = 18

    var body: some View {
        Group {
            if CountdownIcon.isEmoji(icon) {
                Text(icon).font(.system(size: side * 0.78))
            } else {
                Image(systemName: icon).font(.system(size: side * 0.67, weight: .semibold)).foregroundStyle(tint)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}

private struct HeroTitle: View {
    let model: CountdownModel
    let item: CountdownItem
    @State private var isHovering = false

    var body: some View {
        Button { model.edit(item) } label: {
            HStack(spacing: 6) {
                CountdownGlyph(icon: item.icon, tint: item.tint.color)
                Text(item.title).font(.islandTitle).foregroundStyle(Theme.primary).lineLimit(1)
                Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.secondary).opacity(isHovering ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .contextMenu { ItemActions(model: model, item: item) }
        .help("\(item.title). Click to change it.")
        .accessibilityLabel(item.title)
        .accessibilityHint("Change this date")
    }
}

/// The number, its date and the line from the day it was added.
private struct HeroCount: View {
    let model: CountdownModel
    let item: CountdownItem
    /// Room for the date on a line of its own.
    var isWide = false

    var body: some View {
        let count = model.count(item)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                CountText(count: count)
                if !isWide {
                    Spacer(minLength: 4)
                    detail
                }
            }
            .frame(height: 40)
            if let progress = model.progress(item) {
                LevelBar(level: progress, tint: item.tint.color, height: 4).help("Since the day you added it")
            }
            if isWide { detail.padding(.top, 2) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.title), \(count.text), \(model.detail(item))")
    }
}

extension HeroCount {
    fileprivate var detail: some View {
        Text(model.detail(item)).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
    }
}

private struct CountText: View {
    let count: CountdownCount

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let lead = count.lead { unit(lead) }
            if let word = count.word { Text(word).font(.islandHero) }
            ForEach(Array(count.parts.enumerated()), id: \.offset) { _, part in
                Text(part.value).font(.islandHero).contentTransition(.numericText())
                if !part.unit.isEmpty { unit(part.unit) }
            }
        }
        .fixedSize()
    }

    private func unit(_ text: String) -> some View { Text(text).font(.islandTitle).foregroundStyle(Theme.secondary) }
}

private struct CountdownList: View {
    let model: CountdownModel
    let items: [CountdownItem]

    var body: some View {
        VStack(spacing: 2) {
            ForEach(items) { CountdownRow(model: model, item: $0) }
        }
    }
}

private struct CountdownRow: View {
    let model: CountdownModel
    let item: CountdownItem
    @State private var isHovering = false

    var body: some View {
        Button { model.edit(item) } label: {
            HStack(spacing: 6) {
                CountdownGlyph(icon: item.icon, tint: item.tint.color)
                Text(item.title).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1)
                Spacer(minLength: 6)
                Text(model.count(item).text).font(.islandBody).foregroundStyle(isHovering ? Theme.primary : Theme.secondary).fixedSize()
            }
            .frame(height: 22)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .contextMenu { ItemActions(model: model, item: item) }
        .help("\(model.detail(item)). Click to change it.")
        .accessibilityLabel("\(item.title), \(model.count(item).text), \(model.detail(item))")
        .accessibilityHint("Change this date")
    }
}

private struct ItemActions: View {
    let model: CountdownModel
    let item: CountdownItem

    var body: some View {
        Button("Change…") { model.edit(item) }
        Button("Move up") { model.move(item.id, by: -1) }.disabled(item.id == model.shown.first?.id)
        Button("Move down") { model.move(item.id, by: 1) }.disabled(item.id == model.shown.last?.id)
        if model.preferences.values.showsWhileClosed(.countdown) {
            Button("Show this one while closed") { model.options.closed = .item(item.id) }
                .disabled(model.options.closed == .item(item.id))
        }
        Divider()
        Button("Delete", role: .destructive) { model.delete(item.id) }
    }
}
