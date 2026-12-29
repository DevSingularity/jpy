import SwiftUI

struct NotesView: View {
    let model: NotesModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.notes.symbol, title: ActivityID.notes.title) }
    }
}
