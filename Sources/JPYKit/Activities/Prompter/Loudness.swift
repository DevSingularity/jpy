import Foundation

/// How loud sound is, once every `VoiceGate.step`. Nothing else of it is kept.
struct Loudness {
    private let steps: Int
    /// Below this is the hum of a fan or a desk, and hardly any of a voice.
    private let keep: Float
    private var last: (sample: Float, passed: Float) = (0, 0)
    private var sum: Float = 0
    private var count = 0

    init(sampleRate: Double) {
        steps = max(1, Int(sampleRate * VoiceGate.step))
        keep = Float(exp(-2 * Double.pi * 200 / sampleRate))
    }

    /// The levels that are complete, in decibels. Minus infinity for no sound at all, as from a microphone that is muted.
    mutating func levels(of samples: some Sequence<Float>) -> [Double] {
        var levels: [Double] = []
        for sample in samples {
            last = (sample, keep * (last.passed + sample - last.sample))
            sum += last.passed * last.passed
            count += 1
            guard count == steps else { continue }
            levels.append(10 * log10(Double(sum) / Double(steps)))
            (sum, count) = (0, 0)
        }
        return levels
    }
}
