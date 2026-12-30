import Foundation
import Observation

/// Something jpy cannot do until the person does something about it.
enum Attention: Equatable, Identifiable {
    case permission(WelcomePermission, WelcomePermission.Status)
    /// macOS still lists jpy as allowed, but it is not.
    case forgotten
    case copiesBlocked
    case shortcutsTaken(Int)
    /// The service no longer takes the token.
    case refused(ConnectorID)
    case loginBlocked

    var id: String {
        switch self {
        case .permission(let permission, _): permission.id
        case .forgotten: "forgotten"
        case .copiesBlocked: "copies"
        case .shortcutsTaken: "shortcuts"
        case .refused(let service): service.rawValue
        case .loginBlocked: "login"
        }
    }
}

/// Whether everything the person uses can work. Reads only, until a button is clicked.
@MainActor @Observable
final class JPYStatus {
    private(set) var items: [Attention] = []
    /// Never allowed and never asked for. Only an offer.
    private(set) var optional: [Attention] = []
    private(set) var isAsking = false
    /// macOS never says that somebody refused Accessibility, and asking again can show nothing.
    private var askedForAccessibility = false
    @ObservationIgnored private let services: Services
    @ObservationIgnored private let access: WelcomeAccess
    @ObservationIgnored private let login: LoginItem?

    init(services: Services, access: WelcomeAccess? = nil, login: LoginItem? = nil) {
        (self.services, self.login) = (services, login)
        self.access = access ?? (services.isDemo ? WelcomeAccess { _ in .granted } request: { _ in } : .live(services))
        refresh()
    }

    func refresh() {
        services.clipboard.refreshAccess()
        // Somebody may be turning it on in System Settings right now.
        if login?.status == .needsApproval { login?.refresh() }
        let all = Self.items(for: services.preferences.values, status: status, isForgotten: !services.isDemo && AccessMemory.shared.isForgotten,
                             isClipboardBlocked: services.clipboard.isBlocked, takenShortcuts: services.quick.unavailableShortcuts.count,
                             hasOtherTasks: services.connections.connected.contains { [.todoist, .linear].contains($0) }, refused: refused,
                             isLoginBlocked: login?.status == .needsApproval)
        if all.needed != items { items = all.needed }
        if all.optional != optional { optional = all.optional }
    }

    /// macOS does not say when a switch in System Settings changes, also not when one is turned off. Only while the page is on screen.
    func follow(every pause: Duration = .seconds(1)) async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: pause)
        }
    }

    private var refused: [ConnectorID] {
        let isInUse = services.preferences.values.inUse.contains
        let hub = if case .failed(let failure) = services.pulls.status { [.badToken, .missingRights].contains(failure) } else { false }
        return (isInUse(.tasks) ? services.tasks.problems.filter { $0.needsToken && $0.id != .reminders }.map(\.id) : []) + (isInUse(.pulls) && hub ? [.github] : [])
    }

    func ask(for permission: WelcomePermission) async {
        guard !isAsking else { return }
        isAsking = true
        await access.request(permission)
        isAsking = false
        if permission == .accessibility { askedForAccessibility = true }
        refresh()
    }

    private func status(of permission: WelcomePermission) -> WelcomePermission.Status {
        let status = access.status(permission)
        return permission == .accessibility && status == .notAsked && askedForAccessibility ? .denied : status
    }

    static func items(for values: PreferenceValues, status: (WelcomePermission) -> WelcomePermission.Status, isForgotten: Bool = false,
                      isClipboardBlocked: Bool = false, takenShortcuts: Int = 0, hasOtherTasks: Bool = false, refused: [ConnectorID] = [],
                      isLoginBlocked: Bool = false) -> (needed: [Attention], optional: [Attention]) {
        let missing = WelcomePermission.needed(by: values).compactMap { permission -> Attention? in
            // Tasks works without Reminders then.
            if permission == .reminders, hasOtherTasks { return nil }
            let status = status(permission)
            if status == .granted { return nil }
            return permission == .accessibility && isForgotten ? .forgotten : .permission(permission, status)
        }
        /// macOS says no only after somebody clicked Allow, or when it worked and was turned off. Before that nobody asked for it,
        /// except with the switch for volume and brightness, which does nothing without it.
        func isOptional(_ item: Attention) -> Bool {
            guard case .permission(let permission, .notAsked) = item else { return false }
            return permission != .accessibility || !values.replacesSystemAlerts
        }
        let needed = missing.filter { !isOptional($0) }
            + (isLoginBlocked ? [.loginBlocked] : [])
            + refused.map(Attention.refused)
            + (isClipboardBlocked && values.running.contains(.clipboard) && values.clipboardOptions.keepsHistory ? [.copiesBlocked] : [])
            + (takenShortcuts > 0 ? [.shortcutsTaken(takenShortcuts)] : [])
        return (needed, missing.filter(isOptional))
    }
}
