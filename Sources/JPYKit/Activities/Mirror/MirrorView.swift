import SwiftUI

struct MirrorView: View {
    let model: MirrorModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.mirror.symbol, title: ActivityID.mirror.title) }
    }
}
