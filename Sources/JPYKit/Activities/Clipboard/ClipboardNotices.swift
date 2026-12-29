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

struct ClipboardAccessBanner: View {
    @Environment(\.openURL) private var openURL
    var padding: CGFloat = 8

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill").font(.islandCaption).foregroundStyle(Theme.orange)
            Text("New copies are not kept").font(.islandCaption).lineLimit(1)
            Spacer(minLength: 0)
            Button("Allow access") { openURL(ClipboardAccess.settings) }
                .buttonStyle(.plain).font(.islandCaption).foregroundStyle(Theme.cyan)
        }
        .padding(.horizontal, padding)
        .frame(height: 20)
    }
}
