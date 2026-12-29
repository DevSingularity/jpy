import SwiftUI

struct DevicesView: View {
    let model: DevicesModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.devices.symbol, title: ActivityID.devices.title) }
    }
}
