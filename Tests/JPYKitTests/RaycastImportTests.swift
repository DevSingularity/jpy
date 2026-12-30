import Foundation
import Testing
@testable import JPYKit

@MainActor @Suite struct RaycastImportTests {
    private func load(_ json: String, snippets: [Snippet] = [], links: [QuickLink] = []) throws -> RaycastImport {
        try RaycastImport(Data(json.utf8), snippets: snippets, links: links)
    }

    @Test func readsSnippets() throws {
        let found = try load(#"""
        [{"name": "Email", "text": "sam@example.com", "keyword": "@@"},
         {"name": "Plain", "text": "No keyword"},
         {"name": "Stamp", "text": "{datetime} {cursor}{clipboard}"},
         {"name": "Later", "text": "{date offset=\"+2d\"} and {code}"}, {"name": "Tab", "text": "{browser-tab}"},
         {"name": "", "text": "nameless"}, {"name": "Odd", "text": 5}]
        """#)
        #expect(found.snippets.map(\.name) == ["Email", "Plain", "Stamp", "Later", "Tab"])
        #expect(found.snippets.map(\.keyword) == ["@@", "", "", "", ""])
        #expect(found.snippets[2].text == "{datetime} {cursor}{clipboard}")
        #expect(found.unfilled == 1)
        #expect((found.foundSnippets, found.empty) == (7, 2))
    }

    @Test func skipsWhatIsThereAndLeavesKeywordsAlone() throws {
        let mine = [Snippet(name: "Email", keyword: ";Mail", text: "sam@example.com")]
        let found = try load(#"""
        [{"name": "Email", "text": "sam@example.com", "keyword": "@@"},
         {"name": "Other", "text": "x", "keyword": ";mail"},
         {"name": "Other", "text": "x"}]
        """#, snippets: mine)
        #expect(found.snippets.map(\.name) == ["Other"])
        #expect(found.snippets[0].keyword.isEmpty)
        #expect((found.known, found.takenKeywords) == (2, 1))
    }

    @Test func readsLinksAndLeavesOutWhatCannotOpen() throws {
        let found = try load(#"""
        [{"name": "Duck", "link": "https://duckduckgo.com/?q={argument}"},
         {"name": "Google", "link": "https://google.com/search?q={argument name=\"query\"}", "iconName": "x"},
         {"name": "Old", "link": "https://example.com/{Query}"},
         {"name": "Site", "link": "https://example.com"},
         {"name": "Repo", "link": "https://github.com/{argument name=\"org\"}/{argument name=\"repo\"}"},
         {"name": "Folder", "link": "~/Projects/my-app", "openWith": "Code"},
         {"name": "File", "link": "file:///etc/hosts"},
         {"name": "Script", "link": "javascript:alert(1)"},
         {"name": "Copied", "link": "https://example.com/{clipboard}"},
         {"name": "Tab", "link": "https://example.com/{browser-tab}"}]
        """#, links: [QuickLink(name: "Site", address: "https://example.com")])
        #expect(found.links.map(\.address) == ["https://duckduckgo.com/?q={argument}", "https://google.com/search?q={argument name=\"query\"}", "https://example.com/{argument name=\"Query\"}",
                                              "https://github.com/{argument name=\"org\"}/{argument name=\"repo\"}", "~/Projects/my-app", "/etc/hosts", "https://example.com/{clipboard}"])
        #expect(found.links.map(\.app) == [nil, nil, nil, nil, "Code", nil, nil])
        #expect(found.unusable == ["Script", "Tab"])
        #expect((found.foundLinks, found.known) == (10, 1))
    }

    @Test func refusesOtherFiles() throws {
        for json in ["", "{}", "[1, 2]", #"[{"title": "x"}]"#, #"{"name": "x", "text": "y"}"#] {
            #expect(throws: RaycastImport.Failure.wrongFormat) { try load(json) }
        }
        #expect(try load("[]").foundSnippets == 0)
        #expect(throws: RaycastImport.Failure.backup) { try RaycastImport.read(URL(filePath: "/tmp/all.rayconfig")) }

        let large = FileManager.default.temporaryDirectory.appending(path: "jpy-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: large) }
        try Data(count: RaycastImport.maxSize + 1).write(to: large)
        #expect(throws: RaycastImport.Failure.tooLarge) { try RaycastImport.read(large) }
    }

    @Test func addsToWhatIsThereAndASecondTimeFindsNothingNew() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jpy-import-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = QuickModel(preferences: Preferences(defaults: nil), folder: folder), before = model.links
        let json = #"[{"name": "Email", "text": "sam@example.com"}, {"name": "Duck", "link": "https://duckduckgo.com/?q={argument}"}]"#
        model.add(try load(json, snippets: model.snippets, links: model.links))
        #expect(model.snippets.map(\.name) == ["Email"])
        #expect(model.links.dropLast() == before[...])
        let again = try load(json, snippets: model.snippets, links: model.links)
        #expect(again.snippets.isEmpty && again.links.isEmpty && again.known == 2)
        let old = try load(json, links: [QuickLink(name: "Duck", address: "https://duckduckgo.com/?q={query}")])
        #expect(old.links.isEmpty, "Brought along before blanks had names")
    }
}
