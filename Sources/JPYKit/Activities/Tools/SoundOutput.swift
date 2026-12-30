import Foundation
import Observation

struct OutputDevice: Identifiable, Equatable, Sendable {
    let id: UInt32
    let name: String
}

@MainActor
protocol AudioOutputs: AnyObject {
    /// What macOS lets people choose, by name.
    var all: [OutputDevice] { get }
    var current: UInt32? { get }
    /// False when macOS refuses.
    func select(_ id: UInt32) -> Bool
    /// Calls back when a device comes or goes, or another one is chosen.
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}

/// Where sound comes out. Always shows what macOS uses, never what was asked for.
@MainActor @Observable
final class SoundOutput {
    private(set) var devices: [OutputDevice] = []
    private(set) var current: OutputDevice?
    /// The one macOS did not switch to.
    private(set) var refused: OutputDevice?

    @ObservationIgnored private let outputs: any AudioOutputs
    @ObservationIgnored private var isDemo = false

    init(outputs: any AudioOutputs = CoreAudioOutputs()) { self.outputs = outputs }

    var others: [OutputDevice] { devices.filter { $0 != current } }
    var name: String { refused.map { "Cannot use \($0.name)" } ?? current?.name ?? "No output" }

    /// Listens only while something shows the state.
    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        guard visible else {
            refused = nil
            return outputs.stopListening()
        }
        outputs.listen { [weak self] in self?.refresh() }
        refresh()
    }

    func select(_ device: OutputDevice) {
        guard !isDemo, device != current else { return }
        let isDone = outputs.select(device.id)
        refresh()
        refused = isDone ? nil : device
    }

    private func refresh() {
        devices = outputs.all
        let id = outputs.current
        let now = devices.first { $0.id == id }
        if now != current { refused = nil }
        current = now
    }

    func loadDemo() {
        isDemo = true
        devices = [OutputDevice(id: 1, name: "MacBook Pro Speakers"), OutputDevice(id: 2, name: "Maya's earbuds"), OutputDevice(id: 3, name: "Studio Display")]
        current = devices[0]
    }
}
