import SwiftUI

struct PullsView: View {
    let model: PullsModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.pulls.symbol, title: ActivityID.pulls.title) }
    }
}
