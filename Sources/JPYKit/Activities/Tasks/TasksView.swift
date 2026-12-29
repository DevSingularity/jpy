import SwiftUI

struct TasksView: View {
    let model: TasksModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.tasks.symbol, title: ActivityID.tasks.title) }
    }
}
