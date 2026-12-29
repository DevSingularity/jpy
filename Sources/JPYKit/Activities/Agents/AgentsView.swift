import SwiftUI

struct AgentsView: View {
    let model: AgentsModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.agents.symbol, title: ActivityID.agents.title) }
    }
}
