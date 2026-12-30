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
    /// The input macOS uses now.
    var current: (any InputDevice)? { get }
    /// Calls back when the device, its mute or its volume changes.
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

    private(set) var status = Status.none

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
        guard visible else { return inputs.stopListening() }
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

    private func refresh() { status = Self.status(of: inputs.current) }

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
        status = .ready(name: "MacBook Pro Microphone", isMuted: false)
    }
}
