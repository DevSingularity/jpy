import SwiftUI

struct TimerView: View {
    let model: TimerModel
    let size: ActivitySize

    private var isLive: Bool {
        switch model.mode {
        case .timer: model.countdown.isRunning
        case .stopwatch: model.stopwatch.isRunning
        }
    }

    var body: some View {
        Tile(glow: isLive ? Theme.orange : nil) {
            switch model.mode {
            case .timer: CountdownPane(model: model, size: size)
            case .stopwatch: StopwatchPane(model: model, size: size)
            }
        }
    }
}

/// Hero and mode switch on top, tape in the middle, controls below.
struct TimerLayout<Hero: View, Middle: View, Controls: View>: View {
    @Bindable var model: TimerModel
    let size: ActivitySize
    @ViewBuilder var hero: Hero
    @ViewBuilder var middle: Middle
    @ViewBuilder var controls: Controls

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                hero.frame(height: 40)
                Spacer(minLength: 0)
                if size == .full {
                    // While time runs there is one thing to look at.
                    if model.mode == .timer, model.countdown.phase == .idle, let week = model.week { FocusWeekView(week: week).padding(.trailing, 20) }
                    Segments(options: [(.timer, "Timer"), (.stopwatch, "Stopwatch")], selection: $model.mode)
                } else {
                    IconButton(symbol: ActivityID.timer.symbol, label: "Timer", tint: tint(.timer), isSelected: model.mode == .timer) { model.mode = .timer }
                    IconButton(symbol: "stopwatch.fill", label: "Stopwatch", tint: tint(.stopwatch), isSelected: model.mode == .stopwatch) {
                        model.mode = .stopwatch
                    }
                }
            }
            Spacer(minLength: 0)
            middle
            Spacer(minLength: 0)
            HStack(spacing: 4) { controls }.frame(height: 32)
        }
    }

    private func tint(_ mode: TimerModel.Mode) -> Color { model.mode == mode ? Theme.primary : Theme.secondary }
}

struct MainButton: View {
    let title: String
    let symbol: String
    let size: ActivitySize
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if size == .full {
                Label(title, systemImage: symbol)
            } else {
                Image(systemName: symbol).frame(width: 8)
            }
        }
        .buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.orange))
        .help(title)
        .accessibilityLabel(title)
    }
}
