import AppKit
import Testing
@testable import JPYKit

/// A new row or option has to be put somewhere on purpose. Add it to the index and the setup rules, or to the short lists here.
@MainActor @Suite(.serialized) struct SettingsCompletenessTests {
    /// On every component's page, or the button beside a row that is indexed.
    private static let shared: Set<String> = [
        "Half a page", "Whole page", "On a page", "While closed", "In its own window", "More", "Allow", "Show in Finder", "Erase everything", "Forget", "Refresh now", "Open GitHub", "Save a backup…", "Open a backup…", "Open System Settings", "Connect", "Add",
        "Copy undo", "Copy command", "What it does", "Choose file…", "Download", "Add link", "Add snippet", "Name", "Start", "End", "Weather data by Open-Meteo.com",
        "The usual one", "Same as this Mac", "Another colour", "Red", "Orange", "Yellow", "Green", "Cyan", "Blue", "Violet",
    ]
    /// People's own things, from the demo.
    private static let samples: [SettingsSection: Set<String>] = [
        .appearance: ["With a camera", "Without", "Original look", "Mono look", "Accent look"],
        .search: ["Google", "YouTube", "Wikipedia", "GitHub", "Meeting notes", "Email sign-off"],
        .component(.calendar): ["Family", "Home", "Work", "Birthdays"],
        .component(.weather): ["San Francisco", "Copenhagen"],
        .component(.tasks): ["Home", "Errands", "Inbox", "Clients", "Engineering"],
        .component(.clocks): ["New York", "London", "Tokyo"],
        .component(.countdown): ["Lisbon", "Version 2 launch", "Maya's birthday", "Morning runs"],
        .component(.clipboard): ["Passwords", "Keychain Access", "1Password", "Bitwarden"],
        .component(.script): ["Disk space", "Git status", "Visitors", "Battery health", "card", "scripts for xbar and SwiftBar"],
        .component(.windows): Set(WindowAction.allCases.map(\.title) + ["Name of a new scene"] + ["Work", "Recording", "Travel"].flatMap { ["Bring back \($0)", "More for \($0)"] }),
        .shortcuts: Set((1...40).map { "\($0) without a shortcut" }),
        .alerts: ["Open Devices"],
        .component(.devices): ["Desk mouse", "Maya's earbuds", "Keyboard", "Kitchen speaker"],
    ]
    /// Not lists of options: a gallery, a board, a manager and a page to read.
    private static let withoutRows: Set<SettingsSection> = [.library, .pages, .setups, .about]

    @Test(arguments: SettingsSection.main + ActivityID.library.map(SettingsSection.component))
    func everythingHasANameAndCanBeFound(section: SettingsSection) {
        let items = Screen.settings(section).items()
        #expect(items.count > 3, "The page is empty, so this checked nothing.")
        let nameless = items.filter(\.lacksName)
        #expect(nameless.isEmpty, "\(nameless.map { "\($0.role) \($0.value) at \($0.frame)" })")

        // A renamed option cannot leave a result that leads nowhere.
        let rows = SettingsIndex.rows.filter { $0.section == section }.compactMap(\.row)
        let missing = Set(rows).subtracting(items.flatMap { [$0.label, $0.value] })
        #expect(missing.isEmpty, "Not on their page: \(missing.sorted())")

        guard !Self.withoutRows.contains(section) else { return }
        let known = Set((rows + Self.samples[section, default: []] + Self.shared + ["Reset \(section.title) to its defaults"]).map { $0.lowercased() })
        let controls = items.filter { AXItem.controls.contains($0.role) && $0.role != "AXImage" }.map(\.label)
        let unknown = controls.filter { label in !Self.names(label).contains { known.contains($0.lowercased()) } }
        #expect(unknown.isEmpty, "In neither SettingsIndex nor the exceptions: \(unknown)")
    }

    /// "Move Tokyo up" and "Tokyo, 9 hours ahead" are about "Tokyo".
    private static func names(_ label: String) -> [String] {
        let subject = label.wholeMatch(of: #/(?:Move|Remove|Delete|Edit|Show|Stop ignoring|Clear) (.+?)(?: up| down| shortcut)?/#).map { String($0.1) }
        let shortcut = label.wholeMatch(of: #/(.+) shortcut, .+/#).map { String($0.1) }
        return [label, subject, shortcut, label.components(separatedBy: ", ").first].compactMap { $0 }
    }

    /// Kept out of shared setups, but switched with your own.
    private static let staysHere: [String: String] = [
        "hiddenCalendars": "identifiers", "newEventCalendar": "identifiers", "tasksOptions.destination": "identifiers", "tasksOptions.hiddenPlaces": "identifiers",
        "devicesOptions.closedDevice": "identifiers", "devicesOptions.hidden": "identifiers", "devicesOptions.order": "identifiers", "mirrorOptions.camera": "identifiers",
        "clocksOptions.closedLeft": "places", "clocksOptions.closedRight": "places", "clocksOptions.plannerPlace": "places", "temperatureUnit": "places",
        "calendarOptions.keepsWorkingHours": "personal hours", "calendarOptions.workStart": "personal hours", "calendarOptions.workEnd": "personal hours",
        "calendarOptions.callBrowser": "identifiers",
        "agentsOptions.showsProject": "privacy", "agentsOptions.followsSessions": "privacy", "tasksOptions.closed": "privacy", "countdownOptions.closed": "privacy", "prompterOptions.hidesFromScreenSharing": "privacy",
        "clipboardOptions.keepsHistory": "privacy", "mirrorOptions.photos": "privacy",
        "pastesDirectly": "needs a permission", "replacesSystemHUD": "needs a permission", "prompterOptions.followsVoice": "needs a permission", "prompterOptions.movesWhileSpeaking": "needs a permission", "shelfOptions.showsDownloads": "needs a permission",
        "agentsOptions.accounts": "folders of this Mac", "toolsOptions.shortcuts": "identifiers", "shelfOptions.keepsAfterDragOut": "deletes", "captureOptions.folder": "identifiers", "scriptMinutes": "belongs to a command",
        "scriptOptions.showsProgress": "makes a folder",
    ]

    @Test func everyOptionIsSharedPersonalOrLeftOutOnPurpose() {
        let options = Set(PreferenceValues().fields.keys)
        let decided = Set(SetupFile.rules.keys).union(PreferenceValues.personal).union(SetupFile.arrangement)
        let undecided = options.subtracting(decided).subtracting(Self.staysHere.keys)
        #expect(undecided.isEmpty, "In neither SetupFile.rules nor PreferenceValues.personal nor the exceptions: \(undecided.sorted())")
        let stale = Set(Self.staysHere.keys).subtracting(options.subtracting(decided)).union(decided.subtracting(options))
        #expect(stale.isEmpty, "Listed, but gone or listed twice: \(stale.sorted())")
    }

    @Test func theMenuSwitchesSetups() throws {
        let preferences = Preferences(defaults: nil)
        var opened = 0
        let menu = SetupMenu(preferences: preferences) { opened += 1 }
        menu.menuNeedsUpdate(menu)
        #expect(menu.items.map(\.title) == ["Manage Setups…"])

        preferences.values.addSetup(named: "Work")
        preferences.values.calmMotion.toggle()
        preferences.values.addSetup(named: "Travel")
        menu.menuNeedsUpdate(menu)
        #expect(menu.items.map(\.title) == ["Work", "Travel", "", "Manage Setups…"])
        #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["Travel"])

        menu.performActionForItem(at: 0)
        #expect(preferences.values.setups.first { $0.id == preferences.values.activeSetup }?.name == "Work")
        menu.performActionForItem(at: 3)
        #expect(opened == 1)
    }

    /// Weather has six and a link to its data. The tools to choose from are one list, and so are your calendars.
    @Test(arguments: [(.weather, 7), (.system, 7), (.calendar, 8), (.tools, 10)] as [(ActivityID, Int)])
    func aLongPageShowsWhatPeopleChangeAndSearchFindsTheRest(activity: ActivityID, inSight: Int) throws {
        let section = SettingsSection.component(activity), navigation = SettingsNavigation()
        navigation.section = section
        func rows() -> Set<String> {
            let shown = Set(AccessibilityTree.read(SettingsPage(services: Screen.demoServices(), navigation: navigation), size: CGSize(width: 560, height: 1400)).flatMap { [$0.label, $0.value] })
            return Set(SettingsIndex.rows.filter { $0.section == section }.compactMap(\.row)).intersection(shown)
        }
        let closed = rows()
        #expect(closed.count == inSight, "\(closed.sorted())")
        let hidden = try #require(SettingsIndex.rows.first { $0.section == section && !closed.contains($0.row ?? "") })
        navigation.open(hidden)
        #expect(rows().contains(hidden.row ?? ""))
    }

    @Test func moreOpensForAResultAndClosesOnAnotherPage() throws {
        let navigation = SettingsNavigation()
        navigation.open(try #require(SettingsIndex.hits(for: "calm motion").first))
        #expect(navigation.showsMore)
        navigation.section = .connections
        #expect(!navigation.showsMore)
    }
}
