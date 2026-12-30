import Foundation
import Testing
@testable import JPYKit

@Suite struct ImportedTextTests {
    private static let words = ["café", "京都", "🪴", "e\u{301}", "{date}", "{clipboard}", "{", "100%"]

    @Test func copiedTextStaysLiteralInSnippetsAndBackups() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var random = Seeded(state: 8)
        for _ in 0..<12 {
            let words = (0..<8).compactMap { _ in Self.words.randomElement(using: &random) }
            let copied = words.joined(separator: " ")
            let snippet = Snippet(name: "Reply", text: "Message: {clipboard}")
            let expanded = snippet.expanded(from: .init { _ in copied }).text
            #expect(expanded == "Message: " + copied)
            try Data(expanded.utf8).write(to: folder.appending(path: "note.txt"))
            let saved = try AppBackup(folder: folder, defaults: MemoryDefaults())
            let imported = try AppBackup(saved.data)
            #expect(imported.files["note.txt"] == Data(expanded.utf8))
        }
    }

    @Test func scriptOutputKeepsUnicodeLabelsAndTheShownLink() throws {
        var random = Seeded(state: 33)
        for index in 0..<16 {
            let label = try #require(Self.words.randomElement(using: &random))
            let link = "https://example.com/status/\(index)"
            let output = ScriptOutput(text: "Status\n\(label) | ready\n\(link)", status: .exited(0))
            #expect(output.details.first?.label == label)
            #expect(output.firstLink?.absoluteString == link)
        }
    }
}
