import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@MainActor @Suite(.serialized) struct SettingsLibraryTests {
    // MARK: Finding

    @Test(arguments: [("pomodoro", .timer), ("color picker", .tools), ("caffeine", .tools), ("webcam", .mirror), ("stickies", .notes), ("batteries", .devices), ("github", .pulls),
                      ("todoist", .tasks), ("google calendar", .calendar), ("zoom", .calendar), ("world clock", .clocks), ("airdrop", .shelf), ("terminal", .script), ("autocue", .prompter),
                      ("  Weather ", .weather), ("snap windows", .windows), ("claude", .agents), ("birthday", .countdown),
                      ("speed test", .system), ("clean keyboard", .tools), ("microphone", .tools), ("connect headphones", .devices)] as [(String, ActivityID)])
    func whatPeopleCallItLeadsToIt(query: String, activity: ActivityID) {
        #expect(LibrarySearch.found(query).first == activity, "\(LibrarySearch.found(query))")
    }

    @Test func anOptionLeadsToItsComponentAndAMistakeIsForgiven() {
        #expect(LibrarySearch.found("humidity") == [.weather])
        #expect(LibrarySearch.found("calender").first == .calendar)
        #expect(LibrarySearch.found("wether").first == .weather)
    }

    @Test func nothingTypedIsEverythingAndNonsenseIsNothing() {
        #expect(LibrarySearch.found("") == ActivityID.library && LibrarySearch.found("  ") == ActivityID.library)
        #expect(LibrarySearch.found("qzxv").isEmpty)
        #expect(LibrarySearch.found("", for: .work) == ActivityID.library.filter { $0.category == .work })
        #expect(LibrarySearch.found("pomodoro", for: .work).isEmpty)
        #expect(LibrarySearch.found(String(repeating: "timer ", count: 20_000)).count <= ActivityID.library.count)
    }

    // MARK: What a card says

    /// Whatever macOS has to be asked for on the way in is said before.
    @Test func aCardSaysWhatMacOSWillAsk() {
        for permission in WelcomePermission.allCases {
            let activity: ActivityID = switch permission {
            case .calendar: .calendar
            case .reminders: .tasks
            case .accessibility: .windows
            case .camera: .mirror
            case .screen: .capture
            }
            #expect(activity.need?.question != nil, "\(activity)")
        }
        #expect([ActivityID.prompter, .devices, .tools].allSatisfy { $0.need?.question != nil })
        #expect(ActivityID.allCases.filter { $0.need == nil }.allSatisfy { $0.connectors.isEmpty })
        #expect(ActivityID.pulls.need?.text.contains("GitHub") == true && ActivityID.notes.need == nil)
    }

    @Test func aCardSaysWhereItIsInUse() {
        var values = PreferenceValues()
        (values.pages, values.pinned, values.compactOrder) = ([Page(left: .calendar, right: nil), Page(left: .timer, right: .notes)], [.notes, .clipboard], [.timer])
        #expect(values.whereabouts(of: .calendar) == "On page 1")
        #expect(values.whereabouts(of: .timer) == "On page 2, while closed")
        #expect(values.whereabouts(of: .notes) == "On page 2, in the header")
        #expect(values.whereabouts(of: .clipboard) == "In the header")
        #expect(values.whereabouts(of: .weather) == nil)
    }

    private func items(_ values: (inout PreferenceValues) -> Void = { _ in }, tryOut: @escaping (ActivityID) -> Void = { _ in }, query: String = "", shown: ActivityID? = nil) -> [AXItem] {
        let preferences = Preferences(defaults: nil)
        values(&preferences.values)
        return AccessibilityTree.read(LibraryView(preferences: preferences, navigation: SettingsNavigation(), tryOut: tryOut, query: query, shown: shown), size: CGSize(width: 560, height: 6000))
    }

    @Test func everyCardCanBeTriedAndAdded() {
        let items = items { ($0.pages, $0.pinned, $0.compactOrder) = ([Page(left: .timer, right: nil)], [], []) }, labels = Set(items.map(\.label))
        #expect(items.filter(\.lacksName).isEmpty)
        for activity in ActivityID.library {
            #expect(labels.contains("Try \(activity.title)") && labels.contains("More about \(activity.title)"), "\(activity)")
            #expect(labels.contains(activity == .timer ? "Remove Timer" : "Add \(activity.title)"), "\(activity)")
        }
        #expect(labels.contains("Make your own"))
    }

    @Test func nothingFoundOffersToMakeIt() {
        let labels = Set(items(query: "qzxv").flatMap { [$0.label, $0.value] })
        #expect(labels.contains("Make your own") && !labels.contains("Try Timer"))
    }

    @Test func aLargerLookNamesWhatCanBeChanged() {
        let items = items(shown: .timer), words = items.flatMap { [$0.label, $0.value] }
        #expect(items.filter(\.lacksName).isEmpty)
        #expect(words.contains("Try Timer") && words.contains("Library") && words.contains { $0.contains("Long break") })
        #expect(!words.contains("Try Weather"))
    }

    // MARK: Trying

    @Test func tryingChangesNothing() {
        TestWindows.refusesOtherProcesses
        let preferences = Preferences(defaults: nil)
        preferences.values.pages = [Page(left: .calendar, right: nil)]
        let services = Services(preferences: preferences, timer: TimerModel(preferences: preferences, defaults: MemoryDefaults()))
        var presented: [NSPanel] = []
        let windows = StandaloneWindows(services: services, defaults: nil, screen: .init(present: { presented.append($0) }, focus: { _ in }, isClickInApp: { true },
                                                                                       areas: { [CGRect(x: 0, y: 0, width: 1400, height: 900)] }, main: { CGRect(x: 0, y: 0, width: 1400, height: 900) }, pointer: { .zero }))
        let before = preferences.values
        for activity in [ActivityID.clocks, .timer, .mirror] {
            windows.show(activity)
            #expect(services.isVisiting(activity) && services.isShown(activity))
            windows.close(activity)
            #expect(!services.isVisiting(activity) && !services.isShown(activity))
        }
        #expect(presented.count == 3 && preferences.values == before)
    }

    // MARK: Pictures

    @Test func onlyWhatIsSeenIsDrawn() async {
        Showroom.close()
        let look = AppearanceOptions()
        // Scrolled past before its turn.
        let passed = Task { await Showroom.draw(.notes, .half, look) }
        passed.cancel()
        await passed.value
        #expect(Showroom.kept(.notes, .half, look) == nil)
        await Showroom.draw(.clocks, .half, look)
        #expect(Showroom.kept(.clocks, .half, look) != nil)
        // Settings closes while one is still waiting.
        let late = Task { await Showroom.draw(.timer, .half, look) }
        await Task.yield()
        Showroom.close()
        await late.value
        #expect(!Showroom.isOpen)
    }

    // MARK: Colours

    @Test(arguments: [("#3A7BD5", "#3A7BD5"), ("3a7bd5", "#3A7BD5"), (" #fff ", "#FFFFFF"), ("f60", "#FF6600"), ("rgb(255, 107, 44)", "#FF6B2C"), ("#3A7BD580", "#3A7BD5")])
    func aColourCanBeTyped(text: String, saved: String) { #expect(Pigment(typed: text)?.rawValue == saved) }

    @Test(arguments: ["", "blue-ish", "#12", "#GGGGGG", "rgb(999, 0, 0)", String(repeating: "f", count: 9_000)])
    func anythingElseIsNoColour(text: String) { #expect(Pigment(typed: text) == nil) }

    @Test func aColourSaysItsName() {
        #expect(Pigment.hue(.red).name == "Red" && Pigment.custom(0x3A7BD5).name == "#3A7BD5" && Pigment.mac.name == "Same as this Mac")
        #expect(Pigment.hue(.cyan).hex == "#5CD3F5" && Pigment.custom(0x0A0B0C).hex == "#0A0B0C")
    }
}
