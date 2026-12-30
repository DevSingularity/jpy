import AppKit

struct RunningApp: Identifiable, Equatable, Sendable {
    let id: pid_t
    let name: String
}

@MainActor
protocol RunningApps: AnyObject {
    /// The ones with windows, by name, without jpy.
    var all: [RunningApp] { get }
    /// Calls back when an app opened or quit.
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}

@MainActor
final class WorkspaceApps: RunningApps {
    private var observers: [NSObjectProtocol] = []

    nonisolated init() {}

    var all: [RunningApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0 != .current }
            .compactMap { app in app.localizedName.map { RunningApp(id: app.processIdentifier, name: $0) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func listen(_ onChange: @escaping @MainActor () -> Void) {
        stopListening()
        observers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map {
            NSWorkspace.shared.notificationCenter.addObserver(forName: $0, object: nil, queue: .main) { _ in MainActor.assumeIsolated(onChange) }
        }
    }

    func stopListening() {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers = []
    }
}
