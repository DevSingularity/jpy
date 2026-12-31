import Foundation

/// A form that takes a moment, so it is only made once somebody stays on its row.
enum ClipboardLaterForm: Equatable {
    case table, reworded(Rewording), translated

    var title: String {
        switch self {
        case .table: "Table"
        case .reworded(let rewording): rewording.title
        case .translated: "Translated"
        }
    }
}

extension ClipboardModel {
    func hasForms(_ item: ClipboardItem) -> Bool { !laterForms(of: item).isEmpty || !ClipboardForm.all(for: item).isEmpty }

    /// They follow the ones that are there at once.
    func laterForms(of item: ClipboardItem) -> [ClipboardLaterForm] {
        (mayHoldTable(item) ? [.table] : []) + (rewrites(item) ? Rewording.allCases.map(ClipboardLaterForm.reworded) : []) + (translates(item) ? [.translated] : [])
    }

    /// The one whose row is chosen.
    var shownLater: ClipboardLaterForm? {
        guard finder.pane == .forms, finder.chosen.count < 2, let item = finder.subject else { return nil }
        let later = laterForms(of: item), place = finder.actionIndex - ClipboardForm.all(for: item).count
        return later.indices.contains(place) ? later[place] : nil
    }

    func text(of form: ClipboardLaterForm, for item: ClipboardItem) -> String {
        switch form {
        case .table: tableMessage(for: item)
        case .reworded(let rewording): rewrite(of: item, as: rewording)?.message ?? "Rewriting"
        case .translated: translation.flatMap { $0.id == item.id ? $0.outcome.message : nil } ?? "Translating"
        }
    }

    // MARK: The table in a picture

    /// Two rows of two cells are four pieces of text. That much is known without looking again.
    private func mayHoldTable(_ item: ClipboardItem) -> Bool {
        item.kind == .image && TableReader.isOffered && (item.found ?? "").split(whereSeparator: \.isNewline).count > 3
    }

    var shownTable: PictureTable? {
        guard shownLater == .table, let table, table.id == finder.subject?.id, case .found(let found) = table.answer else { return nil }
        return found
    }

    private func tableMessage(for item: ClipboardItem) -> String {
        switch table.flatMap({ $0.id == item.id ? $0.answer : nil }) {
        case .found(let table): table.text
        case .nothing: "There is no table in this picture"
        case .failed: "Could not load the table"
        case nil: "Loading table"
        }
    }

    func readTableShown() async {
        guard shownLater == .table, let item = finder.subject, table?.id != item.id else { return }
        try? await Task.sleep(for: .milliseconds(150))
        if !Task.isCancelled { _ = await wholeTable(of: item) }
    }

    /// nil when there is nothing to paste, or somebody has moved on. Coming back to the row waits for the same answer.
    func wholeTable(of item: ClipboardItem) async -> PictureTable? {
        guard !isDemo, let image = imageURL(for: item) else { return nil }
        let task = tableReading.flatMap { $0.id == item.id ? $0.task : nil } ?? Task { [readTable] in
            // Waits for the picture to be written.
            _ = await payload(for: item)
            return await readTable(image)
        }
        tableReading = (item.id, task)
        let answer = await task.value
        guard finder.pane == .forms, finder.subject?.id == item.id else { return nil }
        table = (item.id, answer)
        // Return tries again.
        if answer == .failed { tableReading = nil }
        return if case .found(let table) = answer { table } else { nil }
    }
}
