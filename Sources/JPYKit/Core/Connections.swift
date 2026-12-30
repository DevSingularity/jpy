import Foundation
import Observation
import Security

enum ConnectorID: String, CaseIterable, Codable, Identifiable {
    case googleCalendar, calendarLink, reminders, todoist, linear, github

    var id: String { rawValue }

    /// How the user connects it.
    enum Method: Equatable {
        /// macOS holds the account.
        case system
        /// A calendar address handed to the Calendar app.
        case link
        /// A personal token the user creates. `page` is where.
        case token(page: URL, hint: String)
    }

    var title: String {
        switch self {
        case .googleCalendar: "Google Calendar"
        case .calendarLink: "Calendar link"
        case .reminders: "Reminders"
        case .todoist: "Todoist"
        case .linear: "Linear"
        case .github: "GitHub"
        }
    }

    var symbol: String {
        switch self {
        case .googleCalendar: "calendar"
        case .calendarLink: "link"
        case .reminders: "checklist"
        case .todoist: "checkmark.circle"
        case .linear: "square.stack.3d.up"
        case .github: "arrow.triangle.pull"
        }
    }

    var summary: String {
        switch self {
        case .googleCalendar: "Syncs both ways through macOS. Add your Google account and turn on Calendars."
        case .calendarLink: "Subscribe to any shared calendar address, such as Outlook or a team calendar. Read only."
        case .reminders: "Your Apple Reminders lists."
        case .todoist: "Tasks due today and overdue."
        case .linear: "Issues assigned to you."
        case .github: "Pull requests, reviews and checks."
        }
    }

    var method: Method {
        switch self {
        case .googleCalendar, .reminders: .system
        case .calendarLink: .link
        case .todoist: .token(page: URL(string: "https://app.todoist.com/app/settings/integrations/developer")!,
                              hint: "Copy the API token from Todoist settings.")
        case .linear: .token(page: URL(string: "https://linear.app/settings/account/security")!,
                             hint: "Create a personal API key with read and write access.")
        case .github: .token(page: URL(string: "https://github.com/settings/personal-access-tokens/new")!,
                             hint: "Give it read access to Pull requests. A fine-grained token covers one owner and cannot read checks, so those show a question mark. A classic token with the repo scope reads them too, but may also change your repositories.")
        }
    }
}

protocol SecretStore {
    func secret(for connector: ConnectorID) -> String?
    func setSecret(_ secret: String?, for connector: ConnectorID) throws
}

struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { SecCopyErrorMessageString(status, nil) as String? ?? "Keychain error \(status)" }
}

struct KeychainStore: SecretStore {
    private func query(_ connector: ConnectorID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.devsingularity.jpy", kSecAttrAccount: connector.rawValue]
    }

    func secret(for connector: ConnectorID) -> String? {
        var query = query(connector)
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func setSecret(_ secret: String?, for connector: ConnectorID) throws {
        guard let secret else {
            let status = SecItemDelete(query(connector) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
            return
        }
        // Updated in place, so a failure never loses the old token.
        let value: [CFString: Any] = [kSecValueData: Data(secret.utf8)]
        var status = SecItemUpdate(query(connector) as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query(connector).merging(value) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }
}

final class MemorySecretStore: SecretStore {
    private var secrets: [ConnectorID: String]
    init(_ secrets: [ConnectorID: String] = [:]) { self.secrets = secrets }
    func secret(for connector: ConnectorID) -> String? { secrets[connector] }
    func setSecret(_ secret: String?, for connector: ConnectorID) throws { secrets[connector] = secret }
}

/// Which token connections exist. Reads the Keychain only when a component asks.
@MainActor @Observable
final class Connections {
    /// Goes up on every change, so models can observe it and reload.
    private(set) var revision = 0
    private(set) var connected: Set<ConnectorID>
    @ObservationIgnored private let store: any SecretStore
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var cache: [ConnectorID: String] = [:]
    private static let key = "connected"

    init(store: any SecretStore, defaults: UserDefaults?) {
        self.store = store
        self.defaults = defaults
        connected = Set((defaults?.stringArray(forKey: Self.key) ?? []).compactMap(ConnectorID.init))
    }

    func token(for connector: ConnectorID) -> String? {
        guard connected.contains(connector) else { return nil }
        if let cached = cache[connector] { return cached }
        cache[connector] = store.secret(for: connector)
        return cache[connector]
    }

    func connect(_ connector: ConnectorID, token: String) throws {
        try store.setSecret(token, for: connector)
        cache[connector] = token
        change { $0.insert(connector) }
    }

    /// Stays connected when the token could not be deleted.
    func disconnect(_ connector: ConnectorID) throws {
        try store.setSecret(nil, for: connector)
        cache[connector] = nil
        change { $0.remove(connector) }
    }

    private func change(_ edit: (inout Set<ConnectorID>) -> Void) {
        edit(&connected)
        revision += 1
        defaults?.set(connected.map(\.rawValue).sorted(), forKey: Self.key)
    }
}
