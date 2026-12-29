import SwiftUI

struct PrompterView: View {
    let model: PrompterModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.prompter.symbol, title: ActivityID.prompter.title) }
    }
}
