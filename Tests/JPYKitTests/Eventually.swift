import Foundation
import Testing

/// Waits for a result instead of a fixed time, so a busy machine cannot fail the test.
@MainActor
func eventually(_ what: Comment, sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool) async throws {
    for _ in 0..<6000 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    Issue.record(what, sourceLocation: sourceLocation)
}

/// Stands still until a test moves it, so nothing ends early or late on a busy machine.
final class TestClock {
    var now: Date
    init(_ now: Date = Date()) { self.now = now }
}
