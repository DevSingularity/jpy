import ServiceManagement
import SwiftUI

/// Whether jpy opens at login. Changes only when somebody clicks the switch, or finishes Welcome with it ticked.
@MainActor @Observable
final class LoginItem {
    /// macOS answers `needsApproval` until somebody turns jpy on in System Settings, and again once they turn it off there.
    enum Status { case off, on, needsApproval }

    /// The list macOS keeps, replaceable in tests.
    struct Access {
        var status: @MainActor () -> Status
        var set: @MainActor (Bool) throws -> Void

        static let system = Access {
            switch SMAppService.mainApp.status {
            case .enabled: .on
            case .requiresApproval: .needsApproval
            default: .off
            }
        } set: { $0 ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }

        /// Remembers without telling macOS.
        static func sample(_ status: Status = .off) -> Access {
            var status = status
            return Access { status } set: { status = $0 ? .on : .off }
        }
    }

    static let choiceKey = "opensAtLogin"

    private(set) var status = Status.off
    private(set) var problem: String?
    @ObservationIgnored private let access: Access
    @ObservationIgnored private let defaults: UserDefaults?

    init(_ access: Access = .system, defaults: UserDefaults? = nil) {
        (self.access, self.defaults) = (access, defaults)
        refresh()
    }

    convenience init(isDemo: Bool) { self.init(isDemo ? .sample() : .system, defaults: isDemo ? nil : .standard) }

    /// Also while macOS still waits, so the switch can take it back.
    var isOn: Bool { status != .off }

    /// What the person last chose. nil when nobody chose yet.
    var choice: Bool? {
        get { defaults?.object(forKey: Self.choiceKey) as? Bool }
        set { defaults?.set(newValue, forKey: Self.choiceKey) }
    }

    /// System Settings can change it too.
    func refresh() {
        let new = access.status()
        if new != status { status = new }
    }

    func set(_ wanted: Bool) {
        (choice, problem) = (wanted, nil)
        guard wanted != isOn else { return }
        do { try access.set(wanted) } catch { problem = "Could not change the login item. \(error.localizedDescription)" }
        refresh()
    }

    static func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}

struct LoginToggle: View {
    let item: LoginItem

    var body: some View {
        Toggle("Open at login", isOn: Binding { item.isOn } set: { item.set($0) })
            .onAppear(perform: item.refresh)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in item.refresh() }
        if item.status == .needsApproval {
            HStack {
                Caution("macOS does not open jpy yet. Turn on jpy under Login Items.")
                Spacer(minLength: 8)
                Button("Open System Settings", action: LoginItem.openSystemSettings).accessibilityLabel("Open System Settings for Login Items")
            }
        }
        if let problem = item.problem { Caution(problem, isError: true) }
    }
}
