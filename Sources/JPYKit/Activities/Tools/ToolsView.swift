import SwiftUI

struct ToolsView: View {
    let model: ToolsModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.tools.symbol, title: ActivityID.tools.title) }
    }
}
