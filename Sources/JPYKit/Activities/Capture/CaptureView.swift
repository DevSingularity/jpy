import SwiftUI

struct CaptureView: View {
    let model: CaptureModel
    let state: NotchState
    let size: ActivitySize

    var body: some View {
        Tile {
            if model.needsPermission {
                CapturePermission(model: model)
            } else if let problem = model.problem {
                CaptureTrouble(problem: problem, model: model)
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
                Text(model.last?.isPicture == true ? "Loading picture" : "Loading text").font(.islandBody).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let reading = model.reading {
            HStack(spacing: 18) {
                CaptureReadingCard(reading: reading, model: model, isAlone: size == .half || !hasPictures)
                if size == .full, hasPictures { CaptureGrid(model: model, columns: 3) }
            }
        } else if hasPictures {
            CaptureGrid(model: model, columns: size == .full ? 6 : 3)
        } else {
            Notice(symbol: ActivityID.capture.symbol, title: "Nothing captured yet", message: "Select text in any picture, video or slide.\nIt lands on your clipboard.")
        }
    }
}

/// Something went wrong, with the step that helps.
private struct CaptureTrouble: View {
    let problem: CaptureModel.Problem
    let model: CaptureModel

    var body: some View {
        if problem == .notSaved {
            notice("Choose a folder", other: ("OK", model.dismissProblem)) { model.openSettings() }
        } else if model.last != nil, problem != .notKept {
            notice("Try again", other: ("OK", model.dismissProblem)) { model.tryAgain() }
        } else {
            notice("OK") { model.dismissProblem() }
        }
    }

    private func notice(_ step: String, other: (title: String, action: () -> Void)? = nil, action: @escaping () -> Void) -> Notice {
        Notice(symbol: "exclamationmark.triangle.fill", title: problem.message, message: problem.detail, actionTitle: step, action: action, other: other)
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
        let actions = model.options.actions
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
            Button { model.callOff() } label: { chip("\(left)", tint: Theme.cyan) }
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

/// Shown only after someone tried to capture.
private struct CapturePermission: View {
    let model: CaptureModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        Notice(symbol: "lock.fill", title: model.problem?.message ?? "macOS has to allow this first",
               message: "Turn on jpy in the list that opens, then reopen jpy.\nOr press ⌃⇧⌘4, select, then click Read it.",
               actionTitle: "Open System Settings", action: { openURL(CaptureAccess.settingsPage) }, other: ("Read it", model.readClipboard))
    }
}
