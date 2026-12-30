import SwiftUI

/// A file that is still on its way. It looks like the card it will become.
struct DownloadCard: View {
    let download: Download
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if let fraction = download.fraction {
                    Ring(progress: fraction, tint: Theme.blue, lineWidth: 4).frame(width: 50, height: 50)
                    Text(download.amount).font(.islandCaption)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "arrow.down").font(.islandValue).foregroundStyle(Theme.blue)
                        Text(download.amount).font(.islandCaption)
                    }
                }
            }
            .foregroundStyle(Theme.primary)
            .shelfPicture()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Downloading \(download.name)")
            .accessibilityValue(download.amount)
            .overlay(alignment: .topTrailing) { if download.canCancel { cancelButton } }
            Text(download.name).shelfName().accessibilityHidden(true)
        }
        .help(download.name)
    }

    private var cancelButton: some View {
        Button(action: cancel) {
            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.primary).frame(width: 20, height: 20)
        }
        .buttonStyle(ChipStyle(radius: 10))
        .padding(4)
        .help("Cancel this download")
        .accessibilityLabel("Cancel \(download.name)")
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
