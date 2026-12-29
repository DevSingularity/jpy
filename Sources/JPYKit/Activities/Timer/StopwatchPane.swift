import SwiftUI

struct StopwatchPane: View {
    let model: TimerModel
    let size: ActivitySize

    private var isRunning: Bool { model.stopwatch.isRunning }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isRunning)) { context in
            // The timeline date can trail a tap on pause or reset by a frame.
            let elapsed = model.stopwatch.elapsed(at: model.instant(isRunning ? context.date : model.now))
            TimerLayout(model: model, size: size) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(TimerFormat.clock(Int(elapsed))).font(.islandHero)
                    Text(TimerFormat.tenth(elapsed)).font(.islandValue).foregroundStyle(Theme.secondary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Elapsed")
                .accessibilityValue(TimerFormat.spoken(Int(elapsed)))
            } middle: {
                Tape(position: elapsed, scale: TapeScale(unit: .second), tint: isRunning ? Theme.orange : Theme.secondary)
                    .accessibilityHidden(true)
            } controls: {
                Spacer(minLength: 0)
                Button("Reset", action: model.resetStopwatch)
                    .buttonStyle(IslandButtonStyle())
                    .disabled(elapsed == 0)
                MainButton(title: isRunning ? "Pause" : "Start", symbol: isRunning ? "pause.fill" : "play.fill", size: size,
                           action: isRunning ? model.pauseStopwatch : model.startStopwatch)
            }
        }
    }
}
