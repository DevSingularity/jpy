import SwiftUI

struct SystemAppList: View {
    let resource: SystemResource
    let options: SystemOptions
    let ranking: SystemRanking

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(resource == .energy ? "Top apps · Estimated" : "Top apps")
                .font(.islandCaption)
                .foregroundStyle(Theme.secondary)
            switch ranking {
            case .loading:
                status("Reading apps")
            case .unavailable:
                status("Could not read apps")
            case .readings(let apps):
                if apps.isEmpty {
                    status("No app activity")
                } else {
                    ForEach(apps.prefix(options.topApps)) { app in
                        SystemAppRow(app: app, value: options.value(for: resource, amount: app.value).label)
                    }
                }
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
    @State private var bundleName: String?

    private var name: String {
        app.demoName ?? bundleName ?? URL(fileURLWithPath: app.id).deletingPathExtension().lastPathComponent
    }

    var body: some View {
        HStack(spacing: 4) {
            Group {
                if let symbol = app.demoSymbol {
                    Image(systemName: symbol)
                        .font(.islandCaption)
                        .foregroundStyle(Theme.secondary)
                } else {
                    AppIconImage(source: .app(app.id))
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
        .frame(height: 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(value)")
        .task(id: app.id) {
            guard app.demoName == nil else { return }
            let path = app.id
            let name = await Task.detached(priority: .utility) { Self.bundleName(at: path) }.value
            if !Task.isCancelled { bundleName = name }
        }
    }

    private nonisolated static func bundleName(at path: String) -> String {
        let fileName = FileManager.default.displayName(atPath: path)
        return Bundle(path: path)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? (fileName.lowercased().hasSuffix(".app") ? String(fileName.dropLast(4)) : fileName)
    }
}
