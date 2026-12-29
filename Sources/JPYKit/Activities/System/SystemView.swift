import SwiftUI

struct SystemView: View {
    let model: SystemModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.system.symbol, title: ActivityID.system.title) }
    }
}
