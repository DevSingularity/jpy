import SwiftUI

/// The timers beside the one on the tile. Takes the place of the tape, which only decorates a running timer.
struct OtherTimers: View {
    let model: TimerModel
    let size: ActivitySize

    /// Four beside a round on half a page need all the room for their times.
    private var isTight: Bool { size == .half && model.beside.count > 3 }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(model.beside, id: \.self) { place in
                TimerChip(run: model.run(at: place), now: model.now, isTight: isTight) { model.show(place) }.frame(maxWidth: 152)
            }
            if model.hasRoom, !isTight { IconButton(symbol: "plus", label: "Add a timer", action: model.add) }
            Spacer(minLength: 0)
        }
        .frame(height: 40)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Other timers")
    }
}

private struct TimerChip: View {
    let run: Countdown
    let now: Date
    let isTight: Bool
    let action: () -> Void

    private var isOver: Bool { if case .finished = run.phase { true } else { false } }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Text(run.label).font(.islandCaption).foregroundStyle(Theme.secondary)
                Text(isOver ? "Done" : TimerFormat.clock(run.secondsLeft(at: now)))
                    .font(.islandTitle).foregroundStyle(isOver ? Theme.orange : run.isRunning ? Theme.primary : Theme.secondary)
                    .minimumScaleFactor(0.8)
            }
            .lineLimit(1)
            .padding(.horizontal, isTight ? 6 : 10)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        }
        .buttonStyle(ChipStyle())
        .help("Show \(run.label)")
        .accessibilityLabel(run.label)
        .accessibilityValue(isOver ? "Done" : (run.isRunning ? "" : "Paused, ") + "\(TimerFormat.spoken(run.secondsLeft(at: now))) left")
        .accessibilityHint("Shows this timer")
    }
}

/// In the menu of the tile, so a single timer looks as it always did.
struct TimerMenu: View {
    let model: TimerModel

    var body: some View {
        if model.mode == .timer, model.shown.phase != .idle {
            Button("Add a timer", action: model.add).disabled(!model.hasRoom)
            if model.shown.session == nil { Button("Name this timer", action: model.startNaming) }
            Divider()
        }
    }
}
