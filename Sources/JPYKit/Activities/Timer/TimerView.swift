import SwiftUI

struct TimerView: View {
    let model: TimerModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.timer.symbol, title: ActivityID.timer.title) }
    }
}
