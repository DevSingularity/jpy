import SwiftUI

struct ShelfView: View {
    let model: ShelfModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.shelf.symbol, title: ActivityID.shelf.title) }
    }
}
