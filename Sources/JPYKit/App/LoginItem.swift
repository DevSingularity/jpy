import ServiceManagement
import SwiftUI

/// Whether jpy opens at login. Changes only when somebody clicks the switch.
@MainActor @Observable
final class LoginItem {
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
        static func sample() -> Access {
            var status = Status.off
            return Access { status } set: { status = $0 ? .on : .off }
        }
    }

    private(set) var isOn = false
    private(set) var problem: String?
    @ObservationIgnored private let access: Access

    init(_ access: Access = .system) {
        self.access = access
        refresh()
    }

    /// System Settings can change it too.
    func refresh() { isOn = access.status() == .on }

    func set(_ wanted: Bool) {
        guard wanted != isOn else { return }
        problem = nil
        do {
            try access.set(wanted)
            if wanted, access.status() == .needsApproval { problem = "Turn on jpy under Login Items in System Settings." }
        } catch {
            problem = "Could not change the login item. \(error.localizedDescription)"
        }
        refresh()
    }
}

struct LoginToggle: View {
    let item: LoginItem

    var body: some View {
        Toggle("Open at login", isOn: Binding { item.isOn } set: { item.set($0) }).onAppear(perform: item.refresh)
        if let problem = item.problem { Text(problem).font(.callout).foregroundStyle(.red) }
    }
}
