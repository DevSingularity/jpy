import ApplicationServices
@testable import JPYKit
import Foundation
import os
import Testing

@Suite struct AppAccessTests {
    private static let keys = AppAccess.Keys(app: "app", everyApp: "all")

    /// A Mac where only these apps were chosen. "all" stands for every app.
    private func mac(_ major: Int, _ minor: Int, allows apps: Set<String>, keys: AppAccess.Keys? = keys, answer: AXError = .success) -> AppAccess {
        AppAccess(version: .init(majorVersion: major, minorVersion: minor, patchVersion: 0), keys: keys, isTrusted: { options in
            // Older systems do not know the key and answer for everything.
            guard let app = options["app"] as? String, (major, minor) >= (27, 3) else { return !apps.isEmpty }
            return apps.contains(app) || apps.contains("all")
        }, focus: { _ in answer }, open: { _ in })
    }

    @Test(arguments: [(14, 0, "Accessibility"), (26, 9, "Accessibility"), (27, 0, "Device Control and Data Access"), (27, 2, "Device Control and Data Access"),
                      (27, 3, "System & App Protection Override"), (28, 0, "System & App Protection Override")])
    func usesTheNameSystemSettingsShows(major: Int, minor: Int, name: String) { #expect(mac(major, minor, allows: []).name == name) }

    @Test func oneAnswerCountsForEveryAppBefore27_3() async {
        for (major, minor) in [(14, 0), (26, 4), (27, 2)] {
            let on = mac(major, minor, allows: ["all"], keys: nil, answer: .apiDisabled), off = mac(major, minor, allows: [], keys: nil)
            #expect(on.reach == .everyApp && on.mayAct(on: "notes") && on.mayAct(on: nil))
            #expect(await on.isAccepted(by: 1))
            #expect(off.reach == .nothing && !off.mayAct(on: "notes"))
        }
    }

    @Test func aChosenAppDoesNotOpenTheOthers() {
        let some = mac(27, 3, allows: ["notes"])
        #expect(some.reach == .chosenApps)
        #expect(some.mayAct(on: "notes") && !some.mayAct(on: "mail") && !some.mayAct(on: nil))
        let all = mac(27, 3, allows: ["all"])
        #expect(all.reach == .everyApp && all.mayAct(on: "mail") && all.mayAct(on: nil))
        #expect(mac(27, 3, allows: []).reach == .nothing)
    }

    @Test func anUnknownAnswerCountsAsNo() {
        let unknown = mac(27, 3, allows: ["all"], keys: nil)
        #expect(unknown.reach == .chosenApps && !unknown.mayAct(on: "notes"))
    }

    /// An app set to Ask First refuses until the person has answered.
    @Test func theAppItselfHasTheLastWord() async {
        for answer in [AXError.success, .noValue, .attributeUnsupported] {
            #expect(await mac(27, 3, allows: ["notes"], answer: answer).isAccepted(by: 1))
        }
        for answer in [AXError.apiDisabled, .cannotComplete, .failure] {
            #expect(await !mac(27, 3, allows: ["notes"], answer: answer).isAccepted(by: 1))
        }
        #expect(await !mac(27, 3, allows: ["notes"]).isAccepted(by: nil))
        #expect(await mac(27, 3, allows: ["all"], answer: .apiDisabled).isAccepted(by: 1))
    }

    /// Some apps answer like this for reasons of their own. Then nobody chose anything, and there is just no window.
    @Test func onlyAChoiceOfAppsMakesARefusal() {
        for (major, minor) in [(14, 0), (26, 4), (27, 2)] { #expect(!mac(major, minor, allows: ["all"], keys: nil).isRefusal(.apiDisabled)) }
        #expect(!mac(27, 3, allows: ["all"]).isRefusal(.apiDisabled))
        #expect(mac(27, 3, allows: ["notes"]).isRefusal(.apiDisabled) && !mac(27, 3, allows: ["notes"]).isRefusal(.noValue))
    }

    /// macOS 27.3 can stay silent when asked, so the page opens as well.
    @Test func asksInTheWayOfEachSystem() {
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        func ask(_ minor: Int, for app: String?) -> [String] {
            asked.withLock { $0 = [] }
            AppAccess(version: .init(majorVersion: 27, minorVersion: minor, patchVersion: 0), keys: Self.keys, isTrusted: { options in
                asked.withLock { $0.append(options.keys.sorted().joined(separator: " ") + " " + (options["app"] as? String ?? "-")) }
                return false
            }, focus: { _ in .apiDisabled }, open: { _ in asked.withLock { $0.append("page") } }).request(for: app)
            return asked.withLock { $0 }
        }
        #expect(ask(2, for: nil) == ["AXTrustedCheckOptionPrompt -"])
        #expect(ask(3, for: nil) == ["AXTrustedCheckOptionPrompt app all", "page"])
        #expect(ask(3, for: "notes") == ["AXTrustedCheckOptionPrompt app notes"])
    }

    /// Without replacing anything, because macOS 26 crashes on options it does not expect. Asks for nothing.
    @Test func theRealQuestionIsSafe() {
        let access = AppAccess()
        #expect((access.reach == .nothing) == !access.isTrusted([:]))
        let answer = access.isTrusted(["unknown": "notes"])
        #expect(answer || access.reach != .everyApp)
    }

    /// A direct question answers for one app and is taken for all of them.
    @Test func nothingElseAsksMacOS() throws {
        let sources = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources").standardizedFileURL
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }
        let asking = try files.filter { $0.pathExtension == "swift" }.filter { try String(contentsOf: $0, encoding: .utf8).contains("AXIsProcessTrusted") }
        #expect(asking.map(\.lastPathComponent) == ["AppAccess.swift"])
    }
}
