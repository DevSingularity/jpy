import SwiftUI

/// Fills the tall panel. `paster.dismiss` closes it.
struct QuickView: View {
    let model: QuickModel
    let paster: Paster

    var body: some View {
        Notice(symbol: "magnifyingglass", title: "Search")
    }
}
