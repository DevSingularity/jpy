import SwiftUI

struct CalendarView: View {
    let model: CalendarModel
    let size: ActivitySize

    var body: some View {
        Tile { Notice(symbol: ActivityID.calendar.symbol, title: ActivityID.calendar.title) }
    }
}
