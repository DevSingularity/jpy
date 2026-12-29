import SwiftUI

struct ClocksView: View {
    let model: ClocksModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.clocks.symbol, title: ActivityID.clocks.title) }
    }
}
