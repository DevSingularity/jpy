import SwiftUI

/// What was read, with what to do next. It is on the clipboard already.
struct CaptureReadingCard: View {
    let reading: CaptureReading
    let model: CaptureModel
    /// Without pictures beside it there is a way back to them.
    let isAlone: Bool
    @State private var hasCopied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            FadingScroll {
                VStack(alignment: .leading, spacing: 4) {
                    if let tableNote { Text(tableNote).font(.islandCaption).foregroundStyle(Theme.secondary) }
                    Text(reading.text).font(.islandBody).textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                Text(note).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if let link = reading.link {
                    // The whole address is above, so nobody opens something they have not seen.
                    Button { openURL(link) } label: { label("Open link") }.buttonStyle(ChipStyle(radius: 12)).help(link.absoluteString)
                }
                if model.tablePicture != nil {
                    Button(action: model.copyTable) { label(tableTitle) }.buttonStyle(ChipStyle(radius: 12)).disabled(model.table == .loading || model.table == .nothing)
                        .help("Pastes as cells in Numbers, Excel and Google Sheets, and as a table in Notes and Pages")
                }
                Button { model.copy(reading); hasCopied = true } label: { label(hasCopied ? "Copied" : model.tablePicture == nil ? "Copy" : "Copy text") }.buttonStyle(ChipStyle(radius: 12))
                IconButton(symbol: "xmark", label: isAlone ? "Close and show the pictures" : "Close") { model.dismissReading() }
            }
            .frame(height: 28)
        }
        .onChange(of: model.table) { if model.table != nil { AccessibilityNotification.Announcement(tableNote ?? tableTitle).post() } }
        .task(id: hasCopied) {
            guard hasCopied else { return }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled { hasCopied = false }
        }
    }

    private var note: String {
        if reading.kind == .code { return "From a code" }
        let words = reading.text.split(whereSeparator: \.isWhitespace).count
        return words == 1 ? "1 word" : "\(words.formatted()) words"
    }

    private var tableTitle: String {
        switch model.table {
        case nil: "Copy as table"
        case .loading: "Loading table"
        case .copied: "Table copied"
        case .nothing: "No table there"
        case .failed: "Try again"
        }
    }

    private var tableNote: String? {
        switch model.table {
        case .copied(let rows, let columns, let holdsFormulas): "Copied \(rows.formatted()) rows and \(columns) columns." + (holdsFormulas ? " The ' in front of a formula keeps it from running." : "")
        case .failed: "Could not load the table."
        case nil, .loading, .nothing: nil
        }
    }

    private func label(_ text: String) -> some View { Text(text).font(.islandBody).fixedSize().padding(.horizontal, 10).frame(height: 24) }
}
