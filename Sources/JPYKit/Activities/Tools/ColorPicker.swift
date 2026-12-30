import AppKit
import Observation

@MainActor @Observable
final class ColorPicker {
    struct Saved: Codable, Equatable {
        var colors: [PickedColor] = []
        var format = ColorFormat.hex
    }

    private(set) var saved = Saved() { didSet { if saved != oldValue { save() } } }
    private(set) var isPicking = false
    /// The colour copied a moment ago, for the confirmation.
    private(set) var copied: PickedColor?

    static let limit = 6
    nonisolated static let key = "tools.colors"

    /// Calls back once with the colour, or nil when cancelled.
    typealias Sampler = @MainActor (@escaping @MainActor (NSColor?) -> Void) -> Void

    @ObservationIgnored private let sample: Sampler
    @ObservationIgnored private let write: @MainActor (String) -> Void
    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private weak var held: NotchState?
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var confirmation: Task<Void, Never>?

    init(defaults: UserDefaults?, sample: @escaping Sampler = ColorPicker.systemSampler, write: @escaping @MainActor (String) -> Void = ColorPicker.copy) {
        self.defaults = defaults
        self.sample = sample
        self.write = write
        if let data = defaults?.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data) { self.saved = saved }
    }

    nonisolated static let systemSampler: Sampler = { done in
        NSColorSampler().show { color in MainActor.assumeIsolated { done(color) } }
    }

    static func copy(_ text: String) {
        Clipboard.write { $0.setString(text, forType: .string) }
    }

    var latest: PickedColor? { saved.colors.first }

    /// Between the last two, since that is how people pick text and what is behind it.
    var contrast: ContrastGrade? {
        guard saved.colors.count > 1 else { return nil }
        return ContrastGrade(ratio: saved.colors[0].contrast(with: saved.colors[1]))
    }

    /// The panel stays open while the loupe is out, since the pointer leaves it.
    func pick(holding state: NotchState) {
        guard !isPicking, !isDemo else { return }
        isPicking = true
        state.holds += 1
        held = state
        sample { [weak self] color in
            guard let self else { return }
            isPicking = false
            release()
            if let color = color.flatMap(PickedColor.init) { add(color) }
        }
    }

    /// Safe to call at any time. Gives the hold back at most once.
    func release() {
        held?.holds -= 1
        held = nil
    }

    func add(_ color: PickedColor) {
        saved.colors = Array(([color] + saved.colors.filter { $0 != color }).prefix(Self.limit))
        copy(color)
    }

    func copy(_ color: PickedColor) {
        guard !isDemo else { return }
        write(color.text(in: saved.format))
        copied = color
        confirmation?.cancel()
        confirmation = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { self?.copied = nil }
        }
    }

    func nextFormat() { setFormat(saved.format.next) }
    func setFormat(_ format: ColorFormat) { saved.format = format }

    private func save() {
        guard !isDemo, let data = try? JSONEncoder().encode(saved) else { return }
        defaults?.set(data, forKey: Self.key)
    }

    func loadDemo() {
        isDemo = true
        saved = Saved(colors: [(1, 0.624, 0.18), (0.431, 0.659, 1), (0.239, 0.863, 0.518), (0.725, 0.647, 1), (1, 0.384, 0.349), (0.96, 0.94, 0.9)]
            .map { PickedColor(red: $0.0, green: $0.1, blue: $0.2) })
    }
}
