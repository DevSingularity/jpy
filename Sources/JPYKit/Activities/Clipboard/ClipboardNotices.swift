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
                   message: "Under Paste from Other Apps, set jpy to Allow.",
                   actionTitle: "Open settings") { openURL(ClipboardAccess.settings) }
        } else if !model.options.keepsHistory {
            Notice(symbol: "pause.fill", title: "History is off", message: "Nothing you copy is kept.",
                   actionTitle: "Turn on", action: model.turnOn)
        } else {
            switch model.status {
            case .loading: Color.clear
            case .failed:
                Notice(symbol: "exclamationmark.triangle.fill", title: "The history did not open",
                       message: "Check that this Mac has free space.", actionTitle: "Try again") { model.start() }
            case .ready:
                Notice(symbol: "doc.on.clipboard.fill", title: "Nothing copied yet",
                       message: "Copy something in any app and it shows up here.\nIt stays on this Mac.")
            }
        }
    }
}

/// One line above a history that is no longer growing. Empty while copies are kept.
struct ClipboardPausedBanner: View {
    let model: ClipboardModel
    var padding: CGFloat = 8
    @Environment(\.openURL) private var openURL

    var body: some View {
        if model.isBlocked {
            line("lock.fill", "New copies are not kept", "Allow access") { openURL(ClipboardAccess.settings) }
        } else if !model.options.keepsHistory {
            line("pause.fill", "History is off", "Turn on", action: model.turnOn)
        }
    }

    private func line(_ symbol: String, _ title: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.islandCaption).foregroundStyle(Theme.orange)
            Text(title).font(.islandCaption).lineLimit(1)
            Spacer(minLength: 0)
            Button(button, action: action).buttonStyle(.plain).font(.islandCaption).foregroundStyle(Theme.cyan)
        }
        .padding(.horizontal, padding)
        .frame(height: 20)
    }
}
