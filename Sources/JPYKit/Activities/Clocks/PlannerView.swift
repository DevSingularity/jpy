import AppKit
import SwiftUI

/// Your day above theirs, lined up on the same moment.
struct PlannerView: View {
    static let labelWidth: CGFloat = 136
    private static let rowHeight: CGFloat = 36

    let model: ClocksModel
    let state: NotchState
    let them: ClockPlace

    var body: some View {
        let plan = DayPlan(window: model.day, home: model.home, them: them)
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                PlannerNote(lines: notes(plan))
                Spacer(minLength: 8)
                actions
            }
            .tileHeader()
            HStack(alignment: .top, spacing: 8) {
                VStack(spacing: 0) {
                    DayStepper(model: model)
                    Spacer(minLength: 0)
                    PersonLabel(name: model.home.displayName, entry: model.localEntry).frame(height: Self.rowHeight)
                    ThemLabel(model: model, state: state, them: them).frame(height: Self.rowHeight)
                }
                .frame(width: Self.labelWidth)
                VStack(spacing: 0) {
                    DayScrubber(model: model)
                    Spacer(minLength: 0)
                    DayBands(model: model, plan: plan, them: them, rowHeight: Self.rowHeight).frame(height: Self.rowHeight * 2)
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if model.free.blocks.isEmpty {
                Button { Task { await model.suggestTimes() } } label: {
                    Text("Suggest times").font(.islandBody).foregroundStyle(Theme.primary).fixedSize().padding(.horizontal, 12).frame(height: 28)
                }
                    .buttonStyle(ChipStyle(radius: 14))
                    .help("Mark the next times that suit both, around your calendar")
                    .padding(.trailing, 4)
            } else {
                IconButton(symbol: "eraser", label: "Remove the marked times", action: model.clearTimes)
            }
            IconButton(symbol: model.copied == .text ? "checkmark" : "doc.on.doc", label: "Copy as text") { model.copyText() }
            IconButton(symbol: model.copied == .picture ? "checkmark" : "photo", label: "Copy as picture") { model.copyPicture() }
            IconButton(symbol: "list.bullet", label: "Show all clocks") { model.fullViewForNow = .list }
            IconButton(symbol: "plus", label: "Add city", action: model.beginAdding)
        }
    }

    /// At most two lines. What is being drawn comes first, a clock change always stays.
    private func notes(_ plan: DayPlan) -> [String] {
        let headsUp = model.headsUp(for: them)
        let freeLine = model.suggestion ?? model.spokenBlock.map(freeText)
        let overlap = plan.sentence(home: model.localTimeZone, format: model.format)
        if let headsUp { return [freeLine ?? overlap, headsUp] }
        return [overlap, freeLine ?? "Drag across your day to mark when you are free"]
    }

    private func freeText(_ block: DateInterval) -> String {
        "Free \(model.format.range(block, in: model.localTimeZone)). That is \(model.format.range(block, in: them.timeZone)) \(them.phrase)"
    }
}

private struct PlannerNote: View {
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                Text(line)
                    .font(index == 0 ? .islandTitle : .islandCaption)
                    .foregroundStyle(index == 0 ? Theme.primary : Theme.secondary)
                    .lineLimit(1)
                    .help(line)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PersonLabel: View {
    let name: String
    let entry: ClockEntry
    var isChoice = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Text(name).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                if isChoice {
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                ClockTime(entry: entry)
                if let day = entry.otherDay {
                    Text(day).font(.islandCaption).foregroundStyle(Theme.violet).fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Their name opens the list of clocks when there is more than one.
private struct ThemLabel: View {
    let model: ClocksModel
    let state: NotchState
    let them: ClockPlace
    @State private var anchor = MenuSpot()

    var body: some View {
        let label = PersonLabel(name: them.displayName, entry: model.entry(for: them), isChoice: model.places.count > 1)
        if model.places.count > 1 {
            Button(action: choose) { label.contentShape(.rect) }
                .buttonStyle(.plain)
                .background { MenuSpotView(anchor: anchor) }
                .help("Compare with someone else")
                .accessibilityHint("Compare with someone else")
        } else {
            label
        }
    }

    /// A menu reaches outside the panel, which would otherwise close under it.
    private func choose() {
        let places = model.places
        let chooser = MenuChooser(titles: places.map(\.displayName), selected: places.firstIndex(of: them))
        if let index = chooser.run(below: anchor, holding: state) { model.options.plannerPlace = places[index].id }
    }
}

@MainActor
private final class MenuChooser: NSObject {
    private let menu = NSMenu()
    private var choice: Int?

    init(titles: [String], selected: Int?) {
        super.init()
        for (index, title) in titles.enumerated() {
            let item = NSMenuItem(title: title, action: #selector(choose), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = index == selected ? .on : .off
            menu.addItem(item)
        }
    }

    /// Returns once the menu has closed.
    func run(below anchor: MenuSpot, holding state: NotchState) -> Int? {
        anchor.open(menu, holding: state)
        return choice
    }

    @objc private func choose(_ item: NSMenuItem) { choice = item.tag }
}
