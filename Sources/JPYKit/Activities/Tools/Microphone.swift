import Foundation
import Observation

/// One audio input. A nil value means the device has no such control, or it cannot be changed.
protocol InputDevice {
    var id: String { get }
    var name: String { get }
    var mute: Bool? { get }
    /// 0...1
    var volume: Float? { get }
    func setMute(_ muted: Bool)
    func setVolume(_ volume: Float)
}

@MainActor
protocol AudioInputs: AnyObject {
    /// What macOS lets people choose, by name.
    var all: [any InputDevice] { get }
    /// False when macOS refuses.
    func select(_ id: String) -> Bool
    /// The input macOS uses now.
    var current: (any InputDevice)? { get }
    /// Calls back when a device comes or goes, another one is chosen, or its mute or volume changes.
    func listen(_ onChange: @escaping @MainActor () -> Void)
    func stopListening()
}

@MainActor @Observable
final class Microphone {
    enum Status: Equatable {
        case none
        case fixed(name: String)
        case ready(name: String, isMuted: Bool)
    }

    struct Choice: Identifiable, Hashable {
        let id: String
        let name: String
    }

    private(set) var status = Status.none
    private(set) var choices: [Choice] = []
    /// The one macOS uses, whatever was asked for.
    private(set) var current: Choice?
    /// The one macOS did not switch to.
    private(set) var refused: Choice?

    static let key = "tools.inputLevels"
    /// For an input that was already silent, so there is no level to go back to.
    static let fallbackLevel: Float = 0.5

    @ObservationIgnored private let inputs: any AudioInputs
    @ObservationIgnored private let defaults: UserDefaults?
    /// Levels from before muting, by device. Saved so quitting while muted does not lose them.
    @ObservationIgnored private var levels: [String: Float]
    @ObservationIgnored private var isDemo = false

    init(inputs: any AudioInputs = CoreAudioInputs(), defaults: UserDefaults?) {
        self.inputs = inputs
        self.defaults = defaults
        levels = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: Float].self, from: $0) } ?? [:]
    }

    /// Listens only while something shows the state.
    func setVisible(_ visible: Bool) {
        guard !isDemo else { return }
        guard visible else {
            refused = nil
            return inputs.stopListening()
        }
        inputs.listen { [weak self] in self?.refresh() }
        refresh()
    }

    /// Works without listening, so a shortcut costs nothing until it is pressed.
    @discardableResult
    func toggle() -> Status {
        guard !isDemo else { return status }
        defer { refresh() }
        guard let device = inputs.current, case .ready(_, let isMuted) = Self.status(of: device) else { return Self.status(of: inputs.current) }
        if device.mute != nil {
            device.setMute(!isMuted)
        } else if isMuted {
            device.setVolume(levels[device.id] ?? Self.fallbackLevel)
        } else {
            remember(device.volume, for: device.id)
            device.setVolume(0)
        }
        return Self.status(of: device)
    }

    func select(_ choice: Choice) {
        guard !isDemo, choice != current else { return }
        let isDone = inputs.select(choice.id)
        refresh()
        refused = isDone ? nil : choice
    }

    private func refresh() {
        let device = inputs.current, now = device.map(Self.choice)
        status = Self.status(of: device)
        choices = inputs.all.map(Self.choice)
        if now != current { refused = nil }
        current = now
    }

    private static func choice(_ device: any InputDevice) -> Choice { Choice(id: device.id, name: device.name) }

    private static func status(of device: (any InputDevice)?) -> Status {
        guard let device else { return .none }
        if let mute = device.mute { return .ready(name: device.name, isMuted: mute) }
        if let volume = device.volume { return .ready(name: device.name, isMuted: volume == 0) }
        return .fixed(name: device.name)
    }

    private func remember(_ level: Float?, for id: String) {
        levels[id] = level
        if let data = try? JSONEncoder().encode(levels) { defaults?.set(data, forKey: Self.key) }
    }

    func loadDemo() {
        isDemo = true
        choices = [Choice(id: "1", name: "MacBook Pro Microphone"), Choice(id: "2", name: "Maya's earbuds")]
        current = choices[0]
        status = .ready(name: choices[0].name, isMuted: false)
    }
}
