import SwiftUI

struct ScriptView: View {
    let model: ScriptModel
    let state: NotchState
    let size: ActivitySize
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    var body: some View {
        Tile {
            if let output = model.output, !output.text.isEmpty {
                dashboard(output)
            } else if let output = model.output {
                let succeeded = output.status.succeeded
                Notice(symbol: succeeded ? ActivityID.script.symbol : "exclamationmark.circle",
                       title: succeeded ? "No output" : output.status.title,
                       message: "Check the saved command in Settings.",
                       actionTitle: succeeded ? "Run again" : "Try again", action: model.runAgain)
            } else if model.isRunning {
                Notice(symbol: ActivityID.script.symbol, title: "Running command", message: model.title)
            } else if model.selection != nil {
                Notice(symbol: ActivityID.script.symbol, title: "Waiting for the next run", actionTitle: "Run now", action: model.runAgain)
            } else {
                Notice(symbol: ActivityID.script.symbol, title: "Show what a command prints",
                       message: "Choose a local example or enter your own shell command.",
                       actionTitle: "Choose a command", action: model.openSettings)
            }
        }
    }

    private func dashboard(_ output: ScriptOutput) -> some View {
        let lines = output.details
        return VStack(alignment: .leading, spacing: 4) {
            headline(output)
            if let level = output.gauge {
                LevelBar(level: level, tint: model.tint, height: 4)
            }
            if !lines.isEmpty || output.truncated {
                FadingScroll(bleeds: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                            detail(line)
                        }
                        if output.truncated {
                            Text("Output limit reached").font(.islandCaption).foregroundStyle(Theme.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func headline(_ output: ScriptOutput) -> some View {
        let label = output.hero.isEmpty ? "Output" : output.hero
        let action = action(for: output)
        if let perform = action.perform {
            Button(action: perform) { heading(output, label: label, symbol: action.symbol) }
                .buttonStyle(BareButtonStyle())
                .onHover { hovering = $0 }
                .onKeyPress(.return) { perform(); return .handled }
                .accessibilityLabel("\(model.options.click.title), \(model.title)")
                .accessibilityValue(accessibleOutput(output, label: label))
                .help(model.options.click.title)
        } else {
            heading(output, label: label, symbol: nil).spoken(model.title, value: accessibleOutput(output, label: label))
        }
    }

    private func heading(_ output: ScriptOutput, label: String, symbol: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(model.title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
                if model.isRunning || !output.status.succeeded {
                    Text(model.isRunning ? "Running" : output.status.title)
                        .font(.islandCaption)
                        .foregroundStyle(model.isRunning ? Theme.secondary : model.tint)
                        .fixedSize()
                }
                if let symbol {
                    Image(systemName: symbol)
                        .font(.islandTitle)
                        .foregroundStyle(hovering ? Theme.primary : Theme.secondary)
                        .frame(width: 28, height: 28)
                }
            }
            .tileHeader()

            // A date or a sentence reads better small and whole than large and cut off.
            ViewThatFits(in: .horizontal) {
                Text(label).font(.islandHero).lineLimit(1)
                Text(label).font(.islandValue).lineLimit(2).minimumScaleFactor(0.8)
            }
            .foregroundStyle(model.tint)
            .frame(height: 42)
            .contentTransition(output.gauge == nil ? .identity : .numericText())
            .animation(reduceMotion ? nil : Theme.content, value: label)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 6))
    }

    private func detail(_ line: ScriptOutput.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(line.label)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if let value = line.value {
                Spacer(minLength: 0)
                Text(value)
                    .foregroundStyle(Theme.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .font(.islandBody)
        .spoken(line.label, value: line.value ?? "")
        .help(line.value.map { "\(line.label) | \($0)" } ?? line.label)
    }

    private func accessibleOutput(_ output: ScriptOutput, label: String) -> String {
        output.status.succeeded ? label : "\(label), \(output.status.title)"
    }

    private func action(for output: ScriptOutput) -> (symbol: String, perform: (() -> Void)?) {
        switch model.options.click {
        case .copy:
            return ("doc.on.doc", {
                guard Clipboard.isLive else { return }
                Clipboard.write { $0.setString(output.text, forType: .string) }
            })
        case .openLink:
            guard let url = output.firstLink else { return ("arrow.up.right", nil) }
            return ("arrow.up.right", { openURL(url) })
        case .runAgain:
            guard !model.isRunning else { return ("arrow.clockwise", nil) }
            return ("arrow.clockwise", { model.runAgain() })
        }
    }
}
