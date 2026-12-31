import SwiftUI

struct ScriptView: View {
    let model: ScriptModel
    let state: NotchState
    let size: ActivitySize
    @Environment(\.openURL) private var openURL

    var body: some View {
        let panes = model.panes(size), next = size == .half ? model.nextPane : nil
        Tile {
            if panes.isEmpty {
                Notice(symbol: ActivityID.script.symbol, title: "Show what a command prints",
                       message: "Choose a local example or enter your own shell command.",
                       actionTitle: "Choose a command", action: model.openSettings)
            } else {
                HStack(alignment: .top, spacing: panes.count > 2 ? 18 : 28) {
                    ForEach(panes) { pane in
                        content(pane, columns: panes.count, trailing: next == nil ? 0 : 28)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .focusSection()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if let next {
                        IconButton(symbol: "chevron.right", label: "Next, \(next.title)", action: model.showNext).offset(x: 6, y: -6)
                    }
                }
            }
        }
        .onAppear { model.appeared(size) }
        .onDisappear { model.disappeared(size) }
        // Another size counts as another view.
        .id(size)
    }

    @ViewBuilder
    private func content(_ pane: ScriptModel.Pane, columns: Int, trailing: CGFloat) -> some View {
        switch pane {
        case .progress: ProgressPane(folder: model.progress, columns: columns, trailing: trailing)
        case .command(let command): CommandPane(model: model, command: command, columns: columns, trailing: trailing)
        }
    }
}

private struct CommandPane: View {
    let model: ScriptModel
    let command: ScriptCommand
    let columns: Int
    let trailing: CGFloat
    @Environment(\.openURL) private var openURL

    private var isRunning: Bool { model.isRunning(command) }
    /// Beside others it has to say which one it is.
    private var name: String? { columns > 1 || trailing > 0 ? command.title : nil }

    var body: some View {
        if let output = model.output(of: command), output.hasContent {
            let status = output.status.succeeded ? isRunning && columns < 3 ? "Running" : nil : isRunning ? "Running" : output.status.title
            ScriptCardView(card: output.shown, title: output.card?.title ?? command.title, tint: model.tint(for: output),
                           status: status ?? (output.card?.needsYou == true ? "Needs you" : nil), isWarning: !isRunning,
                           isTruncated: output.truncated, columns: columns, trailing: trailing, action: action(for: output), runAgain: { model.runAgain(command) })
        } else if let output = model.output(of: command) {
            let succeeded = output.status.succeeded
            Notice(symbol: succeeded ? ActivityID.script.symbol : "exclamationmark.circle",
                   title: succeeded ? "No output" : output.status.title,
                   message: name ?? "Check the saved command in Settings.",
                   actionTitle: succeeded ? "Run again" : "Try again") { model.runAgain(command) }
        } else if isRunning {
            Notice(symbol: ActivityID.script.symbol, title: "Running command", message: command.title)
        } else {
            Notice(symbol: ActivityID.script.symbol, title: columns > 2 ? "Not run yet" : "Waiting for the next run", message: name, actionTitle: "Run now") { model.runAgain(command) }
        }
    }

    private func action(for output: ScriptOutput) -> ScriptCardView.Action? {
        // Whoever wrote the card knows where it should lead.
        if let link = output.card?.link { return .open(link, with: openURL) }
        let click = output.card?.refreshes == true ? .runAgain : model.options.click
        switch click {
        case .copy:
            return .init(title: click.title, symbol: "doc.on.doc") {
                guard Clipboard.isLive else { return }
                Clipboard.write { $0.setString(output.card?.text ?? output.text, forType: .string) }
            }
        case .openLink:
            return output.anyLink.map { link in .init(title: click.title, symbol: "arrow.up.right") { openURL(link) } }
        case .runAgain:
            return isRunning ? nil : .init(title: click.title, symbol: "arrow.clockwise") { model.runAgain(command) }
        }
    }
}
