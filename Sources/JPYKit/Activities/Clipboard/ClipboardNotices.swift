import SwiftUI

enum ClipboardAccess {
    static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!
}

/// Every reason the history can be empty.
struct ClipboardEmptyNotice: View {
    let model: ClipboardModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.isBlocked {
            Notice(symbol: "lock.fill", title: "Clipboard access is off",
                   message: "Allow jpy under Paste from Other Apps in System Settings.",
                   actionTitle: "Open System Settings") { openURL(ClipboardAccess.settings) }
        } else if !model.options.keepsHistory {
            Notice(symbol: "pause.fill", title: "History is off", message: "Nothing you copy is kept.",
                   actionTitle: "Turn on", action: model.turnOn)
        } else if model.isWaiting {
            Notice(symbol: "doc.on.clipboard.fill", title: "Nothing is kept yet", message: "The last step of Welcome asks you first.")
        } else {
            switch model.status {
            case .loading: Notice(symbol: "doc.on.clipboard.fill", title: "Loading copies")
            case .failed:
                Notice(symbol: "exclamationmark.triangle.fill", title: "Could not read your copies",
                       message: "Check that this Mac has free space.", actionTitle: "Try again") { model.start() }
            case .tooNew:
                Notice(symbol: "exclamationmark.triangle.fill", title: "These copies need a newer jpy",
                       message: "They are safe, and show again once jpy is updated.")
            case .ready where model.wasTooLarge:
                Notice(symbol: "exclamationmark.triangle.fill", title: "That copy is too large to keep",
                       message: "It is still on the clipboard until you copy something else.")
            case .ready:
                Notice(symbol: "doc.on.clipboard.fill", title: "Nothing copied yet",
                       message: "Copy something in any app and it shows up here.\nIt stays on this Mac.")
            }
        }
    }
}

/// Offered once. Any answer, or using a copy instead, is the last word.
struct ClipboardPasteOffer: View {
    let model: ClipboardModel
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "return").font(.islandCaption).foregroundStyle(Theme.cyan).accessibilityHidden(true)
            Text("Return can paste for you. jpy needs \(AppAccess.system.shortName) to press ⌘V.").font(.islandCaption).lineLimit(1)
            Spacer(minLength: 0)
            button("No thanks", action: model.settleOffer)
            button("Turn on") {
                // The question from macOS would open behind the panel.
                dismiss()
                model.turnOnPasting()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.islandCaption).fixedSize().padding(.horizontal, 10).frame(height: 24) }
            .buttonStyle(ChipStyle())
    }
}

/// One line above a history that misses something. Empty while copies are kept.
struct ClipboardPausedBanner: View {
    let model: ClipboardModel
    var padding: CGFloat = 8
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.isBlocked {
            line("lock.fill", "New copies are not kept", "Allow access") { openURL(ClipboardAccess.settings) }
        } else if !model.options.keepsHistory {
            line("pause.fill", "History is off", "Turn on", action: model.turnOn)
        } else if model.wasTooLarge {
            line("exclamationmark.triangle.fill", "Your last copy is too large to keep")
        }
    }

    private func line(_ symbol: String, _ title: String, _ button: String? = nil, action: @escaping () -> Void = {}) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.islandCaption).foregroundStyle(Theme.orange)
            Text(title).font(.islandCaption).lineLimit(1)
            Spacer(minLength: 0)
            if let button {
                Button(action: action) { Text(button).font(.islandCaption).fixedSize().padding(.horizontal, 10).frame(height: 24) }
                    .buttonStyle(ChipStyle())
            }
        }
        .padding(.horizontal, padding)
        .frame(height: 24)
    }
}
