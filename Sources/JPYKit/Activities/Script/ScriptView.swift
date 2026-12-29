import SwiftUI

struct ScriptView: View {
    let model: ScriptModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.script.symbol, title: ActivityID.script.title) }
    }
}
