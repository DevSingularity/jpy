import SwiftUI

struct CaptureView: View {
    let model: CaptureModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile {
            if model.needsPermission {
                CapturePermission(model: model)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    CaptureBar(model: model)
                    content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        let hasPictures = !model.pictures.isEmpty
        if model.phase == .reading {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading").font(.islandBody).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let problem = model.problem {
            CaptureProblem(problem: problem, dismiss: model.dismissProblem)
        } else if let reading = model.reading {
            HStack(spacing: 18) {
                CaptureReadingCard(reading: reading, model: model, isAlone: size == .half || !hasPictures)
                if size == .full, hasPictures { CaptureGrid(model: model) }
            }
        } else if hasPictures {
            CaptureGrid(model: model)
        } else {
            VStack(spacing: 3) {
                Text("Nothing captured yet").font(.islandTitle)
                Text("Select text in any picture, video or slide.\nIt lands on your clipboard.").font(.islandCaption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The first action has its name, the rest are icons in one row.
private struct CaptureBar: View {
    let model: CaptureModel

    var body: some View {
        // A running timer takes the room of the longer name on a half tile.
        ViewThatFits(in: .horizontal) {
            row { $0.title }
            row { $0.shortTitle }
        }
        .frame(height: 32)
        .disabled(model.phase == .selecting || model.phase == .reading)
    }

    private func row(_ title: (CaptureAction) -> String) -> some View {
        let actions = model.options.shown
        return HStack(spacing: 2) {
            if let first = actions.first {
                Button { model.perform(first) } label: { Label(title(first), systemImage: first.symbol).lineLimit(1).fixedSize() }
                    .accessibilityLabel(first.title)
                    .buttonStyle(IslandButtonStyle(kind: .filled, tint: Theme.cyan))
                    .help(help(first))
                    .padding(.trailing, 4)
            }
            ForEach(actions.dropFirst()) { action in
                IconButton(symbol: action.symbol, label: action.title) { model.perform(action) }.help(help(action))
            }
            Spacer(minLength: 4)
            if actions.contains(where: \.isPicture) { delay }
        }
    }

    @ViewBuilder
    private var delay: some View {
        if case .waiting(let left) = model.phase {
            Button { model.cancel() } label: { chip("\(left)", tint: Theme.cyan) }
                .buttonStyle(ChipStyle(radius: 14))
                .help("Cancel")
                .accessibilityLabel("Cancel, \(left) seconds left")
        } else {
            let seconds = model.options.delay
            Button { model.preferences.values.captureOptions.nextDelay() } label: { chip(seconds == 0 ? nil : "\(seconds)s", tint: seconds == 0 ? Theme.secondary : Theme.primary) }
                .buttonStyle(ChipStyle(fill: seconds == 0 ? .clear : Theme.raised, radius: 14))
                .help(seconds == 0 ? "Wait before a picture" : "Pictures wait \(seconds) seconds")
                .accessibilityLabel("Self timer")
                .accessibilityValue(seconds == 0 ? "Off" : "\(seconds) seconds")
        }
    }

    private func chip(_ text: String?, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "timer").font(.system(size: 13, weight: .semibold))
            if let text { Text(text).font(.islandBody).contentTransition(.numericText(countsDown: true)) }
        }
        .foregroundStyle(tint)
        .padding(.horizontal, text == nil ? 0 : 9)
        .frame(minWidth: 28)
        .frame(height: 28)
    }

    private func help(_ action: CaptureAction) -> String {
        [action.title, model.options.shortcuts[action]?.label].compactMap { $0 }.joined(separator: "  ")
    }
}

private struct CaptureProblem: View {
    let problem: CaptureModel.Problem
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Text(problem.message).font(.islandTitle)
            Button("Dismiss", action: dismiss).buttonStyle(IslandButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Shown only after someone tried to capture.
private struct CapturePermission: View {
    let model: CaptureModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 5) {
            Text("macOS has to allow this first").font(.islandTitle)
            Text("Turn on jpy under Screen Recording, then reopen it.\nOr press ⌃⇧⌘4, select, and read the clipboard.")
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let problem = model.problem { Text(problem.message).font(.islandCaption).foregroundStyle(Theme.orange) }
            HStack(spacing: 6) {
                Button("Read clipboard") { model.readClipboard() }.buttonStyle(IslandButtonStyle())
                Button("Open settings") { openURL(CaptureAccess.settingsPage) }.buttonStyle(IslandButtonStyle(kind: .filled))
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
