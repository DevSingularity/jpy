import Foundation

/// What Search does to the volume.
enum VolumeChange: Hashable {
    case up, down, mute
    /// In percent.
    case set(Int)

    /// "volume 40", "set volume to 40%".
    init?(typed text: String) {
        guard let match = text.lowercased().wholeMatch(of: #/(?:set )?(?:the )?(?:volume|vol)(?: to)? (\d{1,3}) ?%?/#), let level = Int(match.1), level <= 100 else { return nil }
        self = .set(level)
    }

    var id: String {
        switch self {
        case .up: "up"
        case .down: "down"
        case .mute: "mute"
        case .set(let level): "\(level)"
        }
    }

    var title: String {
        switch self {
        case .up: "Turn the volume up"
        case .down: "Turn the volume down"
        case .mute: "Mute or unmute the sound"
        case .set(let level): "Set the volume to \(level)%"
        }
    }

    var symbol: String {
        switch self {
        case .up: "speaker.wave.3.fill"
        case .down: "speaker.wave.1.fill"
        case .mute: "speaker.slash.fill"
        case .set: "speaker.wave.2.fill"
        }
    }

    var aliases: [String] {
        switch self {
        case .up: ["Volume up", "Louder", "Increase volume"]
        case .down: ["Volume down", "Quieter", "Decrease volume"]
        case .mute: ["Mute sound", "Mute speakers", "Unmute sound", "Toggle mute"]
        case .set: []
        }
    }
}

extension AudioState {
    var spoken: String { isMuted ? "The sound is off." : "The volume is \(Int((level * 100).rounded()))% now." }
}

/// The sound output that macOS uses. Needs no permission.
enum SoundControl {
    /// What it is afterwards. nil when this output has no volume to change.
    static func change(_ change: VolumeChange) -> AudioState? {
        guard let output = AudioOutput.defaultDevice.map(AudioOutput.init) else { return nil }
        let isDone = switch change {
        case .up: output.apply(.volumeUp, fine: false)
        case .down: output.apply(.volumeDown, fine: false)
        case .mute: output.apply(.mute, fine: false)
        case .set(let level): output.set(Double(level) / 100)
        }
        return isDone ? output.state : nil
    }

    /// The ones to switch to, so without the one in use. macOS can take a moment to answer.
    static func others() async -> [OutputDevice] {
        await Task.detached(priority: .userInitiated) { CoreAudioOutputs.list().filter { $0.id != AudioOutput.defaultDevice } }.value
    }
}
