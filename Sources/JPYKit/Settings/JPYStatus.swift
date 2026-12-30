import Foundation
import Observation

/// Something that does not work until the person does something about it.
enum Attention: Equatable, Identifiable {
    case permission(WelcomePermission, WelcomePermission.Status)
    /// macOS still lists jpy as allowed, but it is not.
    case forgotten
    case copiesBlocked
    case shortcutsTaken(Int)

    var id: String {
        switch self {
        case .permission(let permission, _): permission.id
        case .forgotten: "forgotten"
        case .copiesBlocked: "copies"
        case .shortcutsTaken: "shortcuts"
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
                             isClipboardBlocked: services.clipboard.isBlocked, takenShortcuts: services.quick.unavailableShortcuts.count)
        if new != items { items = new }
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
                      isClipboardBlocked: Bool = false, takenShortcuts: Int = 0) -> [Attention] {
        let missing = WelcomePermission.needed(by: values).compactMap { permission -> Attention? in
            let status = status(permission)
            if status == .granted { return nil }
            return permission == .accessibility && isForgotten ? .forgotten : .permission(permission, status)
        }
        return missing
            + (isClipboardBlocked && values.inUse.contains(.clipboard) && values.clipboardOptions.keepsHistory ? [.copiesBlocked] : [])
            + (takenShortcuts > 0 ? [.shortcutsTaken(takenShortcuts)] : [])
    }
}
