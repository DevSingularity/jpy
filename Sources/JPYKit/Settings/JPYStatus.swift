import Foundation
import Observation

/// Something that does not work until the person does something about it.
enum Attention: Equatable, Identifiable {
    case permission(WelcomePermission, WelcomePermission.Status)
    /// macOS still lists jpy as allowed, but it is not.
    case forgotten
    case copiesBlocked
    case shortcutsTaken(Int)
    /// The service no longer takes the token.
    case refused(ConnectorID)

    var id: String {
        switch self {
        case .permission(let permission, _): permission.id
        case .forgotten: "forgotten"
        case .copiesBlocked: "copies"
        case .shortcutsTaken: "shortcuts"
        case .refused(let service): service.rawValue
        }
    }
}

/// Whether everything the person uses can work. Reads only, until a button is clicked.
@MainActor @Observable
final class JPYStatus {
    private(set) var items: [Attention] = []
    private(set) var isAsking = false
    /// macOS never says that somebody refused Accessibility, and asking again can show nothing.
    private var askedForAccessibility = false
    @ObservationIgnored private let services: Services
    @ObservationIgnored private let access: WelcomeAccess

    init(services: Services, access: WelcomeAccess? = nil) {
        self.services = services
        self.access = access ?? (services.isDemo ? WelcomeAccess { _ in .granted } request: { _ in } : .live(services))
        refresh()
    }

    func refresh() {
        services.clipboard.refreshAccess()
        let new = Self.items(for: services.preferences.values, status: status, isForgotten: !services.isDemo && AccessMemory.shared.isForgotten,
                             isClipboardBlocked: services.clipboard.isBlocked, takenShortcuts: services.quick.unavailableShortcuts.count,
                             hasOtherTasks: services.connections.connected.contains { [.todoist, .linear].contains($0) }, refused: refused)
        if new != items { items = new }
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
                      isClipboardBlocked: Bool = false, takenShortcuts: Int = 0, hasOtherTasks: Bool = false, refused: [ConnectorID] = []) -> [Attention] {
        let missing = WelcomePermission.needed(by: values).compactMap { permission -> Attention? in
            // Tasks works without Reminders then.
            if permission == .reminders, hasOtherTasks { return nil }
            let status = status(permission)
            if status == .granted { return nil }
            return permission == .accessibility && isForgotten ? .forgotten : .permission(permission, status)
        }
        return missing
            + refused.map(Attention.refused)
            + (isClipboardBlocked && values.running.contains(.clipboard) && values.clipboardOptions.keepsHistory ? [.copiesBlocked] : [])
            + (takenShortcuts > 0 ? [.shortcutsTaken(takenShortcuts)] : [])
    }
}
