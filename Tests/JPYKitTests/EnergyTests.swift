import AppKit
import Testing
@testable import JPYKit

/// What rests while nobody looks. The numbers are in docs/PERFORMANCE.md, and scripts/livecheck.sh --measure checks them.
@MainActor @Suite struct EnergyTests {
    // MARK: Clipboard

    @Test func theClipboardLooksOftenOnlyAfterAKeyOrAClick() {
        #expect(ClipboardWatcher.interval(quietFor: 0.5) == 0.2)
        #expect(ClipboardWatcher.interval(quietFor: 10) == 1)
        #expect(ClipboardWatcher.interval(quietFor: 600) == 2)
    }

    /// Somebody comes back, copies one thing and then the next.
    @Test func twoCopiesAfterAQuietTimeAreBothKept() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        var quiet = 30.0, seen: [String] = []
        let watcher = ClipboardWatcher(pasteboard: pasteboard, quiet: { quiet }) { board, _ in
            seen.append(board.string(forType: .string) ?? "")
            return true
        }
        watcher.start()
        defer { watcher.stop() }
        // The click that selects comes first, and the copy a good second later.
        quiet = 0
        try await Task.sleep(for: .seconds(1.4))
        for text in ["one", "two"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            try await eventually("\(text) was seen") { seen.last == text }
        }
        #expect(seen == ["one", "two"])
    }
}
