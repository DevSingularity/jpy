import SwiftUI

/// A file that is still on its way. It looks like the card it will become.
struct ComingCard: View {
    let name: String
    /// nil while nobody knows how far it is.
    var progress: Double?
    let amount: String
    let symbol: String
    var tint = Theme.blue
    /// For VoiceOver, with the name.
    let label: String
    var help: String?
    let cancelTitle: String
    let cancelHelp: String
    /// nil when nothing can stop it.
    var cancel: (() -> Void)?

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if let progress {
                    Ring(progress: progress, tint: Theme.blue, lineWidth: 4).frame(width: 50, height: 50)
                    Text(amount).font(.islandCaption)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: symbol).font(.islandValue).foregroundStyle(tint)
                        Text(amount).font(.islandCaption).multilineTextAlignment(.center).lineLimit(3)
                    }
                }
            }
            .padding(.horizontal, 6)
            .foregroundStyle(Theme.primary)
            .shelfPicture()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(amount)
            .overlay(alignment: .topTrailing) { if let cancel { cancelButton(cancel) } }
            Text(name).shelfName().accessibilityHidden(true)
        }
        .help(help ?? name)
    }

    private func cancelButton(_ cancel: @escaping () -> Void) -> some View {
        Button(action: cancel) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.primary).frame(width: 20, height: 20)
        }
        .buttonStyle(ChipStyle(radius: 10))
        .padding(4)
        .help(cancelHelp)
        .accessibilityLabel("\(cancelTitle) \(name)")
    }
}

extension ComingCard {
    init(_ download: Download, cancel: @escaping () -> Void) {
        self.init(name: download.name, progress: download.fraction, amount: download.amount, symbol: "arrow.down", label: "Downloading \(download.name)",
                  cancelTitle: "Cancel", cancelHelp: "Cancel this download", cancel: download.canCancel ? cancel : nil)
    }

    init(_ job: ShelfSmallerQueue.Job, cancel: @escaping () -> Void) {
        self.init(name: job.name, progress: job.percent.map { Double($0) / 100 }, amount: job.amount, symbol: ShelfSmallerQueue.symbol, label: "Making \(job.name) smaller",
                  cancelTitle: "Cancel", cancelHelp: "Stop, and keep only the original", cancel: cancel)
    }

    init(_ outcome: ShelfSmallerQueue.Outcome, dismiss: @escaping () -> Void) {
        self.init(name: outcome.name, amount: outcome.text, symbol: outcome.symbol, tint: outcome.isProblem ? Theme.red : Theme.blue, label: outcome.name, help: outcome.details,
                  cancelTitle: "Dismiss", cancelHelp: "Dismiss", cancel: dismiss)
    }
}

/// Stands where the downloads would be while macOS does not allow them.
struct DownloadsOffCard: View {
    @Environment(\.openURL) private var openURL

    static let message = "macOS does not let jpy see your Downloads folder. Allow it in Privacy & Security, Files & Folders."
    static let page = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!

    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 8) {
                Image(systemName: "lock.fill").font(.islandValue).foregroundStyle(Theme.secondary).accessibilityHidden(true)
                Button { openURL(Self.page) } label: {
                    Text("Allow").font(.islandCaption).foregroundStyle(Theme.primary).padding(.horizontal, 10).frame(height: 24)
                }
                .buttonStyle(ChipStyle())
                .accessibilityLabel("Allow downloads in System Settings")
            }
            .shelfPicture()
            Text("Downloads").shelfName().accessibilityHidden(true)
        }
        .help(Self.message)
    }
}
