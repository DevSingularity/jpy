import Observation

/// Reports a value from preferences now and whenever it changes. Letting go of it ends that.
@MainActor
final class ChoiceWatch<Value: Equatable> {
    private let read: () -> Value
    private let onChange: (Value) -> Void
    private var last: Value?

    init(_ read: @escaping () -> Value, onChange: @escaping (Value) -> Void) {
        self.read = read
        self.onChange = onChange
        follow()
    }

    private func follow() {
        let value = withObservationTracking(read) { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        guard value != last else { return }
        last = value
        onChange(value)
    }
}
