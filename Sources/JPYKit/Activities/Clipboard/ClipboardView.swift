import SwiftUI

struct ClipboardView: View {
    let model: ClipboardModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.clipboard.symbol, title: ActivityID.clipboard.title) }
    }
}
