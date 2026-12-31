import Foundation
import Observation
import Security

/// A service jpy can connect to. Each is one value beside the code that talks to it, and one line in `allCases`.
struct ConnectorID: Identifiable, Hashable, Sendable {
    /// How the user connects it.
    enum Method: Equatable, Sendable {
        /// macOS holds the account.
        case system
        /// A calendar address handed to the Calendar app.
        case link
        /// A personal token the user creates. `page` is where.
        case token(page: URL, hint: String)
    }

    /// In the order people see them.
    static let allCases: [ConnectorID] = [.googleCalendar, .calendarLink, .reminders, .todoist, .linear, .github]

    /// Names its token in the Keychain, and its lists in the options. It can never change.
    let rawValue: String
    let title: String
    let symbol: String
    let summary: String
    let method: Method
    /// What it is for.
    let component: ActivityID
    /// For a service whose tasks come with a token.
    var tasks: (@Sendable (_ token: String, any TaskTransport) -> any TaskSource)?

    var id: String { rawValue }
    static func == (a: Self, b: Self) -> Bool { a.rawValue == b.rawValue }
    func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}

extension ConnectorID {
    static let googleCalendar = ConnectorID(
        rawValue: "googleCalendar", title: "Google Calendar", symbol: "calendar",
        summary: "Syncs both ways through macOS. Add your Google account and turn on Calendars.", method: .system, component: .calendar)
    static let calendarLink = ConnectorID(
        rawValue: "calendarLink", title: "Calendar link", symbol: "link",
        summary: "Subscribe to any shared calendar address, such as Outlook or a team calendar. Read only.", method: .link, component: .calendar)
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
        let saved = defaults?.stringArray(forKey: Self.key) ?? []
        connected = Set(ConnectorID.allCases.filter { saved.contains($0.rawValue) })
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
