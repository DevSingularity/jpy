import SwiftUI

struct WindowsView: View {
    let model: WindowsModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.windows.symbol, title: ActivityID.windows.title) }
    }
}
