import AppKit
import SwiftUI

struct SystemAppList: View {
    let resource: SystemResource
    let options: SystemOptions
    let ranking: SystemRanking
    let incomplete: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(resource == .energy ? "Top apps · Estimated" : "Top apps")
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
            switch ranking {
            case .loading:
                status("Collecting app data")
            case .unavailable:
                status("App data unavailable")
            case .readings(let apps):
                if apps.isEmpty {
                    status("No app activity")
                } else {
                    ForEach(apps.prefix(options.topApps)) { app in
                        SystemAppRow(app: app, value: options.value(for: resource, amount: app.value).label,
                                     rowHeight: incomplete ? 16 : 18)
                    }
                }
            }
            if incomplete {
                Text("Some apps skipped")
                    .font(.islandCaption)
                    .foregroundStyle(Theme.secondary)
                    .help("macOS did not allow access to some apps’ usage data.")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .padding(.top, 4)
    }
}

private struct SystemAppRow: View {
    let app: SystemAppValue
    let value: String
    let rowHeight: CGFloat
    @State private var details: SystemAppDetails?

    private var name: String {
        app.demoName ?? details?.name ?? URL(fileURLWithPath: app.id).deletingPathExtension().lastPathComponent
    }

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if let icon = details?.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: app.demoSymbol ?? "app")
                        .font(.islandCaption)
                        .foregroundStyle(Theme.secondary)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .help(name)
            Spacer(minLength: 0)
            Text(value)
                .foregroundStyle(Theme.secondary)
                .fixedSize()
        }
        .font(.islandCaption)
        .frame(height: rowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value)")
        .task(id: app.id) {
            guard app.demoName == nil else { return }
            let path = app.id
            let details = await Task.detached(priority: .utility) {
                SystemAppDetails(path: path)
            }.value
            if !Task.isCancelled { self.details = details }
        }
    }
}

private struct SystemAppDetails {
    let name: String
    let icon: NSImage

    init(path: String) {
        let bundle = Bundle(path: path)
        let fileName = FileManager.default.displayName(atPath: path)
        name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? (fileName.lowercased().hasSuffix(".app") ? String(fileName.dropLast(4)) : fileName)
        icon = NSWorkspace.shared.icon(forFile: path)
    }
}
