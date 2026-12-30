import AppKit
import SwiftUI

struct ScriptView: View {
    let model: ScriptModel
    let state: NotchState
    let size: ActivitySize
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Tile {
            if let output = model.output, !output.text.isEmpty {
                dashboard(output)
            } else if let output = model.output {
                Notice(symbol: output.status.succeeded ? ActivityID.script.symbol : "exclamationmark.circle",
                       title: output.status.succeeded ? "No output" : output.status.title,
                       message: "Check the saved command in Script settings.",
                       actionTitle: "Run again", action: { model.runAgain() })
            } else if model.isRunning {
                Notice(symbol: ActivityID.script.symbol, title: "Running command", message: model.title)
            } else if model.selection != nil {
                Notice(symbol: ActivityID.script.symbol, title: "Waiting for the next run",
                       actionTitle: "Run now", action: { model.runAgain() })
            } else {
                Notice(symbol: ActivityID.script.symbol, title: "Add a command", message: "Choose an example or enter a shell command in Script settings.")
            }
        }
    }

    private func dashboard(_ output: ScriptOutput) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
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
                        .layoutPriority(1)
                }
                actionButton(output)
            }
            .frame(height: 24)

            Button { performAction(output) } label: {
                Text(output.hero.isEmpty ? "Output" : output.hero)
                    .font(.islandHero)
                    .foregroundStyle(model.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.48)
                    .frame(height: 39)
                    .contentTransition(output.gauge == nil ? .identity : .numericText())
                    .animation(reduceMotion ? nil : Theme.content, value: output.hero)
                    .help(output.hero)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!canPerformAction(output))
            .accessibilityHint(model.options.click.title)
            if let level = output.gauge {
                LevelBar(level: level, tint: model.tint, height: 4)
            }
            if !output.details.isEmpty || output.truncated {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(output.details.enumerated()), id: \.offset) { _, line in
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
        .help(line.value.map { "\(line.label) | \($0)" } ?? line.label)
    }

    @ViewBuilder
    private func actionButton(_ output: ScriptOutput) -> some View {
        switch model.options.click {
        case .copy:
            IconButton(symbol: "doc.on.doc", label: "Copy output") { performAction(output) }
        case .openLink:
            IconButton(symbol: "arrow.up.right", label: "Open link in output") { performAction(output) }
                .disabled(!canPerformAction(output))
        case .runAgain:
            IconButton(symbol: "arrow.clockwise", label: "Run again") { performAction(output) }
                .disabled(!canPerformAction(output))
        }
    }

    private func canPerformAction(_ output: ScriptOutput) -> Bool {
        switch model.options.click {
        case .copy: true
        case .openLink: output.firstLink != nil
        case .runAgain: !model.isRunning
        }
    }

    private func performAction(_ output: ScriptOutput) {
        switch model.options.click {
        case .copy:
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(output.text, forType: .string)
        case .openLink:
            if let url = output.firstLink { openURL(url) }
        case .runAgain:
            model.runAgain()
        }
    }
}
