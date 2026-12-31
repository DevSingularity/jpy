import AppKit
import SwiftUI
import Testing
@testable import JPYKit

/// Text in an open sheet when jpy or the Mac shuts down.
@MainActor @Suite final class SheetDraftTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-drafts-\(UUID().uuidString)")
    private let quitting = Notification.Name("quitting-\(UUID().uuidString)")

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func model() -> QuickModel {
        let model = QuickModel(preferences: Preferences(defaults: nil), folder: folder)
        model.start()
        return model
    }

    /// What the two editors do, with a notice of its own instead of the end of the test run.
    private struct Sheet: View {
        @State var snippet: Snippet
        let isNew: Bool
        let model: QuickModel
        let quitting: Notification.Name
        let edit: String?

        var body: some View {
            Text(snippet.text)
                .keepsDraft(of: $snippet, isNew: isNew, in: model.snippetDrafts, quitting: quitting) { $0.text }
                .onAppear { if let edit { snippet.text = edit } }
        }
    }

    private func open(_ snippet: Snippet, isNew: Bool, in model: QuickModel, edit: String?) -> [String] {
        AccessibilityTree.read(Sheet(snippet: snippet, isNew: isNew, model: model, quitting: quitting, edit: edit), size: CGSize(width: 440, height: 200)) {
            NotificationCenter.default.post(name: self.quitting, object: nil)
        }.map(\.label)
    }

    @Test func whatWasTypedIsOfferedAndNeverReplacesTheSavedOne() throws {
        let first = model(), saved = Snippet(name: "Sign-off", text: "Best")
        first.save(saved)
        #expect(!open(saved, isNew: false, in: first, edit: "Best wishes").contains("Use draft"))
        let next = model()
        #expect(next.snippets == [saved], "The good one stays")
        #expect(next.snippetDrafts?.draft(for: saved, isNew: false)?.text == "Best wishes")
        #expect(open(saved, isNew: false, in: next, edit: nil).contains("Use draft"))
        #expect(!open(Snippet(), isNew: true, in: next, edit: nil).contains("Use draft"), "It belongs to another one")
        var changed = saved
        changed.text = "Best wishes, Sam"
        next.save(changed)
        #expect(next.snippetDrafts?.draft(for: changed, isNew: false) == nil, "Saved, so nothing is left to offer")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "snippet-drafts.json").path))
    }

    @Test func aNewOneComesBackInTheNextNewSheet() throws {
        let first = model()
        #expect(!open(Snippet(), isNew: true, in: first, edit: "Hello").contains("Use draft"))
        let next = model(), draft = try #require(next.snippetDrafts?.draft(for: Snippet(), isNew: true))
        #expect(draft.text == "Hello" && next.snippets.isEmpty)
        next.save(draft)
        #expect(next.snippetDrafts?.draft(for: Snippet(), isNew: true) == nil && next.snippets == [draft])
    }

    @Test func anUntouchedSheetLeavesNothing() {
        let first = model()
        _ = open(Snippet(), isNew: true, in: first, edit: nil)
        #expect(first.snippetDrafts?.draft(for: Snippet(), isNew: true) == nil)
        first.snippetDrafts?.keep(Snippet(text: "private"), isNew: true)
        let kept = first.snippetDrafts?.draft(for: Snippet(), isNew: true)
        kept.map(first.delete)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "snippet-drafts.json").path), "Deleted for good")
    }

    @Test func linksHaveDraftsToo() {
        let model = model(), link = QuickLink(name: "Wiki", address: "https://wiki.example.com")
        model.linkDrafts?.keep(link, isNew: true)
        #expect(model.linkDrafts?.draft(for: QuickLink(), isNew: true) == link && model.links == QuickLink.standard)
        model.save(link)
        #expect(model.linkDrafts?.draft(for: QuickLink(), isNew: true) == nil)
    }
}
