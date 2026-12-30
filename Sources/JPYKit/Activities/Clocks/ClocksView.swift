import SwiftUI

struct ClocksView: View {
    let model: ClocksModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile {
            if model.isAdding {
                CitySearchView(model: model, state: state, size: size)
            } else if model.places.isEmpty {
                Notice(symbol: "globe", title: "No clocks yet", message: "Add the city of someone you talk to.",
                       actionTitle: "Add city", action: model.beginAdding)
            } else if size == .half {
                ClocksGlance(model: model, state: state)
            } else if model.fullView == .planner, let them = model.them {
                PlannerView(model: model, state: state, them: them)
            } else {
                ClocksListView(model: model)
            }
        }
    }
}

/// Time with a quieter AM or PM on the same baseline.
struct ClockTime: View {
    let entry: ClockEntry
    var font = Font.islandTitle

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(entry.timeText).font(font).foregroundStyle(Theme.primary)
            if let period = entry.periodText {
                Text(period).font(.islandCaption).foregroundStyle(Theme.secondary)
            }
        }
        .fixedSize()
    }
}

/// Lit while the person there is working.
struct WorkDot: View {
    let entry: ClockEntry

    var body: some View {
        Circle()
            .fill(entry.isWorkingHours ? Theme.violet : .clear)
            // Full or empty, so it does not take colour to tell them apart.
            .strokeBorder(entry.isWorkingHours ? Theme.violet : Theme.secondary, lineWidth: 1)
            .frame(width: 6, height: 6)
            .help(entry.isWorkingHours ? "Working hours" : "Outside working hours")
            .accessibilityLabel(entry.isWorkingHours ? "Working hours" : "Outside working hours")
    }
}

struct ShiftBadge: View {
    let message: String

    var body: some View {
        Image(systemName: "clock.arrow.2.circlepath")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.violet)
            .help(message)
            .accessibilityLabel(message)
    }
}

/// Half size: the times, and nothing to operate but the way to the planner.
private struct ClocksGlance: View {
    let model: ClocksModel
    let state: NotchState

    var body: some View {
        let entries = model.entries
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                ClockTime(entry: model.localEntry, font: .islandValue)
                Text(model.home.displayName).font(.islandBody).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 4)
                IconButton(symbol: "calendar.badge.clock", label: "Show planner") {
                    model.fullViewForNow = .planner
                    state.solo = .clocks
                }
                IconButton(symbol: "plus", label: "Add city", action: model.beginAdding)
            }
            .tileHeader()
            if entries.count <= 4 {
                rows(entries).frame(maxHeight: .infinity, alignment: entries.count < 3 ? .center : .top)
            } else {
                FadingScroll(bleeds: true) { rows(entries) }
            }
        }
    }

    private func rows(_ entries: [ClockEntry]) -> some View {
        VStack(spacing: 2) {
            ForEach(Array(zip(model.places, entries)), id: \.1.id) { place, entry in
                HStack(spacing: 6) {
                    WorkDot(entry: entry)
                    Text(entry.name).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1)
                    if let message = model.headsUp(for: place) { ShiftBadge(message: message) }
                    Spacer(minLength: 4)
                    Text(entry.otherDay ?? entry.offsetLabel).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
                    ClockTime(entry: entry).frame(minWidth: 62, alignment: .trailing)
                }
                .frame(height: 24)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
