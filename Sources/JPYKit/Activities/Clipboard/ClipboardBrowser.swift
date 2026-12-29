import SwiftUI

/// Searchable history in the tall panel, driven by the keyboard.
struct ClipboardBrowser: View {
    let model: ClipboardModel
    let paster: Paster

    var body: some View {
        Notice(symbol: "doc.on.clipboard.fill", title: "Clipboard")
    }
}
