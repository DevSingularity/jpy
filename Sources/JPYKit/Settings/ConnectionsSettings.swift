import SwiftUI

struct ConnectionsSettings: View {
    let connections: Connections

    var body: some View {
        Section {
            ForEach(ConnectorID.allCases) { ConnectorRow(connector: $0, connections: connections) }
        } footer: {
            SectionNote("Tokens stay in your Keychain and go only to the service they belong to. jpy has no server.")
        }
    }
}

private struct ConnectorRow: View {
    let connector: ConnectorID
    let connections: Connections
    @State private var isEditing = false
    @State private var input = ""
    @State private var failure: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: connector.symbol).frame(width: 22).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connector.title)
                    Text(connector.summary).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                action
            }
            if isEditing { editor }
            if let failure { Text(failure).font(.callout).foregroundStyle(.red) }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var action: some View {
        switch connector.method {
        case .system:
            Button("Open settings") { openURL(systemPane) }
        case .link:
            Button(isEditing ? "Cancel" : "Add") { toggleEditor() }
        case .token:
            if connections.connected.contains(connector) {
                Button("Disconnect", action: disconnect)
            } else {
                Button(isEditing ? "Cancel" : "Connect") { toggleEditor() }
            }
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch connector.method {
        case .system:
            EmptyView()
        case .link:
            HStack {
                TextField("Calendar address", text: $input, prompt: Text("https://example.com/team.ics")).labelsHidden()
                Button("Subscribe", action: subscribe).disabled(input.isEmpty)
            }
        case .token(let page, let hint):
            HStack {
                SecureField("Token", text: $input, prompt: Text("Paste the token")).labelsHidden()
                Button("Save", action: save).disabled(trimmed.isEmpty)
            }
            HStack(spacing: 4) {
                Text(hint).foregroundStyle(.secondary)
                Link("Open \(connector.title)", destination: page)
            }
            .font(.callout)
        }
    }

    private var trimmed: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var systemPane: URL {
        connector == .reminders
            ? URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!
            : URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")!
    }

    private func toggleEditor() {
        isEditing.toggle()
        input = ""
        failure = nil
    }

    private func save() {
        do {
            try connections.connect(connector, token: trimmed)
            toggleEditor()
        } catch {
            failure = "Could not save the token. \(error.localizedDescription)"
        }
    }

    private func disconnect() {
        do {
            try connections.disconnect(connector)
            failure = nil
        } catch {
            failure = "Could not delete the token. \(error.localizedDescription)"
        }
    }

    /// The Calendar app handles subscriptions, repeating events included.
    private func subscribe() {
        guard let url = CalendarLink.subscription(from: trimmed) else {
            failure = "That is not a calendar address. It should start with https or webcal."
            return
        }
        openURL(url)
        toggleEditor()
    }
}

enum CalendarLink {
    /// Plain http is refused, since these addresses are often secret.
    static func subscription(from text: String) -> URL? {
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              ["https", "webcal"].contains(scheme), parts.host?.isEmpty == false else { return nil }
        parts.scheme = "webcal"
        return parts.url
    }
}
