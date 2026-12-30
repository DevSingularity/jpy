import AVFoundation

/// Hands over audio from the current input, and carries on when the input changes, such as when AirPods connect.
final class MicrophoneFeed: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "jpy.prompter.microphone")
    private let onBuffer: @Sendable (AVAudioPCMBuffer) -> Void
    private let onLost: @Sendable () -> Void
    private var observer: NSObjectProtocol?

    init(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void, onLost: @escaping @Sendable () -> Void) {
        self.onBuffer = onBuffer
        self.onLost = onLost
    }

    func start() throws {
        try queue.sync {
            try connect()
            observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.queue.async { self?.reconnect() }
            }
        }
    }

    func stop() {
        queue.sync {
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            disconnect()
        }
    }

    private func reconnect() {
        guard observer != nil else { return }
        disconnect()
        do { try connect() } catch { onLost() }
    }

    private func connect() throws {
        let input = engine.inputNode, format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw VoiceProblem.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { [onBuffer] buffer, _ in onBuffer(buffer) }
        engine.prepare()
        try engine.start()
    }

    private func disconnect() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}
