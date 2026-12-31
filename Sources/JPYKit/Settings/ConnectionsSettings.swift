import AppKit
import SwiftUI

struct ConnectionsSettings: View {
    let services: Services

    var body: some View {
        Section {
            ForEach(ConnectorID.allCases) { connector in
                if connector == .googleCalendar {
                    GoogleGuide(model: services.calendar, preferences: services.preferences)
                } else {
                    ConnectorRow(connector: connector, connections: services.connections)
                }
            }
        } footer: {
            SectionNote("Tokens stay in your Keychain and go only to their own service.")
        }
    }
}

struct ConnectorRow: View {
    let connector: ConnectorID
    let connections: Connections
    @State var isEditing = false
    @State var failure: String?
    @State private var asking: Task<Void, Never>?
    @State private var input = ""
    @State private var note: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: connector.symbol).frame(width: 22).foregroundStyle(.secondary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connector.title)
                    Text(usesCLI ? "\(connector.summary) Uses your GitHub CLI login." : connector.summary).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                action.accessibilityHint(connector.title)
            }
            if isEditing { editor }
            if let note { Text(note).font(.callout).foregroundStyle(.secondary) }
            if let failure { Caution(failure, isError: true) }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var action: some View {
        switch connector.method {
        case .system:
            Button("Open System Settings") { openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!) }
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
                Button("Save", action: save).disabled(trimmed.isEmpty || isAsking)
            }
            HStack(spacing: 4) {
                Text(hint).foregroundStyle(.secondary)
                Link("Open \(connector.title)", destination: page)
            }
            .font(.callout)
            if connector == .github, connections.offersGitHubCLI { cliLogin }
        }
    }

    private var isAsking: Bool { asking != nil }
    private var usesCLI: Bool { connector == .github && connections.usesGitHubCLI }

    private var cliLogin: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Or use the login that GitHub CLI already has. It can also change your repositories, but jpy only reads. jpy never saves it, and asks for it again after each start.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(isAsking ? "Asking GitHub CLI" : "Use my GitHub CLI login") { asking = Task { await useCLI() } }.disabled(isAsking)
        }
        .padding(.top, 4)
    }

    private func useCLI() async {
        failure = nil
        var problem: (any Error)?
        do { try await connections.connectGitHubCLI() } catch { problem = error }
        // After Cancel another one may be asking already.
        guard !Task.isCancelled else { return }
        asking = nil
        if problem == nil, isEditing { toggleEditor() }
        if let problem, !(problem is CancellationError) { failure = ((problem as? GitHubCLI.Failure) ?? .noAnswer).text }
    }

    private var trimmed: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func toggleEditor() {
        asking?.cancel()
        asking = nil
        isEditing.toggle()
        input = ""
        failure = nil
        note = nil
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
        guard let address = CalendarLink(trimmed) else {
            failure = "A calendar address starts with https or webcal."
            return
        }
        toggleEditor()
        switch address {
        case .open(let url):
            openURL(url)
        case .paste(let text):
            Clipboard.write {
                $0.setString(text, forType: .string)
                // Keeps a secret address out of clipboard histories.
                $0.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
            }
            if let calendar = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") { openURL(calendar) }
            note = "Address copied. In Calendar, choose File, New Calendar Subscription, and paste it."
        }
    }
}

/// Handing an https address to Calendar as webcal would lose the promise of encryption, and these addresses are often secret.
enum CalendarLink: Equatable {
    case open(URL), paste(String)

    init?(_ text: String) {
        guard let parts = URLComponents(string: text), parts.host?.isEmpty == false, let url = parts.url else { return nil }
        switch parts.scheme?.lowercased() {
        case "webcal": self = .open(url)
        case "https": self = .paste(text)
        default: return nil
        }
    }
}
