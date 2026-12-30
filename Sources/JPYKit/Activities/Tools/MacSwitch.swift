import Foundation
import Observation

/// One setting of the Mac that is on or off. Replaced in tests.
@MainActor
protocol SwitchAccess: AnyObject {
    /// nil when this macOS does not offer it.
    var isOn: Bool? { get }
    func set(_ isOn: Bool)
    /// Calls back when it changes elsewhere.
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}

/// Always shows what macOS says, never what was asked for.
@MainActor @Observable
final class MacSwitch {
    private(set) var isOn: Bool?

    @ObservationIgnored private let access: any SwitchAccess
    @ObservationIgnored private var isDemo = false

    init(_ access: any SwitchAccess) { self.access = access }

    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        guard visible else { return access.stopListening() }
        access.listen { [weak self] in self?.refresh() }
        refresh()
    }

    /// Works without being shown, for Search and shortcuts. nil when macOS does not offer it.
    @discardableResult
    func toggle() -> Bool? {
        guard !isDemo else { return isOn }
        if let now = access.isOn { access.set(!now) }
        refresh()
        return isOn
    }

    private func refresh() { isOn = access.isOn }

    func loadDemo(isOn: Bool) { (isDemo, self.isOn) = (true, isOn) }
}
