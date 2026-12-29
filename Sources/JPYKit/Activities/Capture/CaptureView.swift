import SwiftUI

struct CaptureView: View {
    let model: CaptureModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.capture.symbol, title: ActivityID.capture.title) }
    }
}
