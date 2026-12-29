import SwiftUI

struct CountdownView: View {
    let model: CountdownModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.countdown.symbol, title: ActivityID.countdown.title) }
    }
}
