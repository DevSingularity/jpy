import SwiftUI

struct TimePassedView: View {
    let model: CountdownModel
    let size: ActivitySize

    var body: some View {
        let units = TimePassed.Unit.allCases.map(model.passed)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Time passed").font(.islandTitle)
                Text(model.dateLine).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 4)
                IconButton(symbol: "flag.checkered", label: "Show your dates") { model.pageForNow = .dates }
                IconButton(symbol: "plus", label: "Add a date", action: model.newDraft)
            }
            .frame(height: 28)
            if size == .full {
                HStack(spacing: 24) { ForEach(units, content: column) }.frame(maxHeight: .infinity)
            } else {
                VStack(spacing: 4) { ForEach(units, content: row) }
            }
        }
    }

    private func column(_ unit: TimePassed) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(unit.title).font(.islandBody).foregroundStyle(Theme.secondary)
            Text(unit.percent).font(.islandValue)
            LevelBar(level: unit.fraction, tint: Theme.yellow)
            Text(unit.left).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(unit.title), \(unit.percent) passed, \(unit.left)")
    }

    private func row(_ unit: TimePassed) -> some View {
        HStack(spacing: 10) {
            Text(unit.title).font(.islandBody).foregroundStyle(Theme.secondary).frame(width: 40, alignment: .leading)
            LevelBar(level: unit.fraction, tint: Theme.yellow)
            Text(unit.percent).font(.islandTitle).frame(width: 36, alignment: .trailing)
        }
        .frame(height: 20)
        .help(unit.left)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(unit.title), \(unit.percent) passed, \(unit.left)")
    }
}
