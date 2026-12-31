import Foundation
import UniformTypeIdentifiers

/// A setup to share. Only what `rules` lists goes in or comes out, so new options stay private until someone adds them there.
struct SetupFile {
    enum Failure: Error, Equatable {
        case tooLarge, notASetup, tooNew, empty

        var message: String {
            switch self {
            case .tooLarge: "This file is too large to be a setup."
            case .notASetup: "This is not a jpy setup."
            case .tooNew: "This setup needs a newer version of jpy."
            case .empty: "There is nothing in this setup that jpy can use."
            }
        }
    }

    /// Types are checked by reading the value as the option it belongs to. Everything with more room than that needs a rule.
    enum Rule {
        case any, list, optional
        case within(ClosedRange<Double>)
        case oneOf([Int])
        case text([String])
    }

    static let type = UTType(filenameExtension: "jpysetup", conformingTo: .json) ?? .json
    static let sizeLimit = 128 * 1024
    private static let format = "jpy-setup"
    private static let version = 1

    static let arrangement: Set<String> = ["pages", "pinned", "compactOrder"]

    /// Left out on purpose: names, places, commands, identifiers, shortcuts, privacy choices and anything that deletes.
    static let rules: [String: Rule] = [
        "opensOnHover": .any, "hoverDelay": .within(0...1), "tapsTrackpad": .any, "growsForFiles": .any, "calmMotion": .any, "hidesInFullscreen": .any, "showsAlertsInFullscreen": .any, "display": .any, "keepsRightSideFree": .any, "tucksAway": .any,
        "showsHUD": .any, "hudOptions.showsLevels": .any, "showsChargingHUD": .any,
        "hudOptions.volume": .any, "hudOptions.brightness": .any, "hudOptions.keyboardLight": .any, "hudOptions.headphones": .any,
        "hudOptions.lowBattery": .any, "hudOptions.batteryThreshold": .within(5...50), "hudOptions.duration": .any, "hudOptions.style": .any,
        "weatherOptions.details": .any, "weatherOptions.windUnit": .any, "weatherOptions.rainUnit": .any, "weatherOptions.airQualityScale": .any,
        "weatherOptions.period": .any, "weatherOptions.closed": .any, "weatherOptions.jacketBelow": .oneOf(WeatherAdvice.jacketChoices),
        "timerSound": .any, "focusMinutes": .within(1...180), "breakMinutes": .within(1...180), "prompterSpeed": .within(60...300),
        "calendarOptions.closedText": .any, "calendarOptions.notice": .oneOf(CalendarOptions.notices), "calendarOptions.announcesCalls": .any, "calendarOptions.offersMirror": .any,
        "calendarOptions.alert": .any, "calendarOptions.alertsFor": .any, "calendarOptions.showsTimeLeft": .any,
        "calendarOptions.strip": .any, "calendarOptions.daysAhead": .oneOf(CalendarOptions.reaches), "calendarOptions.showsAllDay": .any, "calendarOptions.showsDeclined": .any,
        "timerOptions.longBreakEvery": .oneOf([0] + Array(2...8)), "timerOptions.longBreakMinutes": .within(1...180), "timerOptions.startsBreaks": .any, "timerOptions.holdsAlerts": .any,
        "timerOptions.endSound": .text(TimerOptions.sounds), "timerOptions.closedText": .any,
        "shelfOptions.opensOnDrag": .any, "shelfOptions.alwaysCopies": .any, "shelfOptions.dropActions": .list,
        "agentsOptions.tools": .list, "agentsOptions.compact": .any, "agentsOptions.hero": .any, "agentsOptions.chart": .any, "agentsOptions.showsPace": .any,
        "agentsOptions.lowLimitPercent": .within(0...100), "agentsOptions.warnsAboutLimits": .any, "agentsOptions.saysWhenDone": .any,
        "agentsOptions.showsWaiting": .any, "agentsOptions.playsSound": .any,
        "systemOptions.order": .list, "systemOptions.hidden": .any, "systemOptions.opensTo": .any,
        "systemOptions.closedRight": .any, "systemOptions.closedLeft": .optional, "systemOptions.refresh": .oneOf(SystemRefresh.allCases.map(\.rawValue)),
        "systemOptions.networkUnit": .any, "systemOptions.warnings": .any, "systemOptions.appCount": .oneOf(Array(0...3)),
        "mirrorOptions.isFlipped": .any, "mirrorOptions.zoom": .within(MirrorOptions.zoomRange), "mirrorOptions.shape": .any, "mirrorOptions.hasLight": .any,
        "tasksOptions.grouping": .any, "tasksOptions.order": .any, "tasksOptions.overdueFirst": .any, "tasksOptions.showsDone": .any, "tasksOptions.defaultDue": .any,
        "pullsOptions.hideDrafts": .any, "pullsOptions.hideBots": .any, "pullsOptions.order": .any, "pullsOptions.closed": .any, "pullsOptions.saysWhenChecksFinish": .any,
        "scriptOptions.minutes": .within(1...1440), "scriptOptions.colorsByExitStatus": .any, "scriptOptions.closed": .any, "scriptOptions.click": .any,
        "clipboardOptions.rows": .any, "clipboardOptions.tile": .any, "clipboardOptions.playsSound": .any, "clipboardOptions.pastesPlain": .any, "clipboardOptions.movesUsed": .any,
        "notesOptions.textSize": .any, "notesOptions.counter": .any, "notesOptions.checksSpelling": .any,
        "clocksOptions.timeFormat": .any, "clocksOptions.fullView": .any, "clocksOptions.closedShowsPeriod": .any,
        "toolsOptions.tools": .list, "toolsOptions.awakeSpan": .any, "toolsOptions.batteryFloor": .oneOf(ToolsOptions.batteryFloors), "toolsOptions.sleepsWhileLocked": .any,
        "windowsOptions.layouts": .list, "windowsOptions.gap": .within(0...32), "windowsOptions.cyclesSizes": .any,
        "prompterOptions.textSize": .any, "prompterOptions.columnWidth": .any, "prompterOptions.lineSpacing": .any, "prompterOptions.highlight": .any,
        "prompterOptions.isMirrored": .any, "prompterOptions.countdown": .oneOf(PrompterOptions.countdowns), "prompterOptions.pausesOnHover": .any, "prompterOptions.usesClicker": .any, "prompterOptions.stopsAfterParts": .any,
        "devicesOptions.warnBelow": .oneOf(DevicesOptions.warnings), "devicesOptions.announcesHeadphones": .any, "devicesOptions.closedOnlyWhenLow": .any, "devicesOptions.showsCharging": .any,
        "captureOptions.actions": .list, "captureOptions.joinsLines": .any, "captureOptions.hasSound": .any, "captureOptions.destination": .any, "captureOptions.format": .any,
        "captureOptions.includesPointer": .any, "captureOptions.delay": .oneOf(CaptureOptions.delays),
        "appearanceOptions.colours": .any, "appearanceOptions.accent": .any, "appearanceOptions.ownColours": .any, "appearanceOptions.letters": .any,
        "appearanceOptions.isWhiteWhileClosed": .any, "appearanceOptions.surface": .any, "appearanceOptions.outline": .any,
        "countdownOptions.style": .any, "countdownOptions.hoursOnLastDay": .any, "countdownOptions.sort": .any, "countdownOptions.keepsPast": .any, "countdownOptions.page": .any, "countdownOptions.remindsDayBefore": .any,
    ]

    let name: String
    let fields: PreferenceFields
    /// Entries this version does not know or does not accept.
    let skipped: Int

    init(_ setup: Setup) {
        name = setup.name
        fields = Self.checked(setup.fields)
        skipped = 0
    }

    init(_ data: Data) throws(Failure) {
        guard data.count <= Self.sizeLimit else { throw .tooLarge }
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], object["format"] as? String == Self.format,
              let version = object["version"] as? Int, let options = object["options"] as? PreferenceFields else { throw .notASetup }
        guard version <= Self.version else { throw .tooNew }
        fields = Self.checked(options)
        guard !fields.isEmpty else { throw .empty }
        name = Setup.cleaned(object["name"] as? String ?? "")
        skipped = options.count - fields.count
    }

    /// Reads no more than a setup can need.
    init(contentsOf url: URL) throws(Failure) {
        let hasScope = url.startAccessingSecurityScopedResource()
        defer { if hasScope { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true, let file = try? FileHandle(forReadingFrom: url) else { throw .notASetup }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: Self.sizeLimit + 1) else { throw .notASetup }
        try self.init(data)
    }

    var data: Data {
        let object: [String: Any] = ["format": Self.format, "version": Self.version, "name": name, "options": fields]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    // MARK: Checking

    private static func checked(_ fields: PreferenceFields) -> PreferenceFields {
        var result = fields.reduce(into: PreferenceFields()) { result, field in
            if let rule = rules[field.key], let value = checked(field.value, as: field.key, rule) { result[field.key] = value }
        }
        result["pages"] = pages(fields["pages"])
        result["pinned"] = (fields["pinned"] as? [Any]).map { Array(activities($0).prefix(PreferenceValues.headerLimit)).map(\.rawValue) }
        result["compactOrder"] = (fields["compactOrder"] as? [Any]).map {
            Array(activities($0).filter(ActivityID.closedChoices.contains).prefix(PreferenceValues.closedLimit)).map(\.rawValue)
        }
        return result
    }

    private static func checked(_ value: Any, as path: String, _ rule: Rule) -> Any? {
        var value = value
        var acceptsNull = false
        switch rule {
        case .any: break
        case .optional: acceptsNull = true
        case .list:
            guard let list = value as? [String], !list.isEmpty, list.count <= 64 else { return nil }
            // A shortcut of somebody's own exists only on their Mac.
            value = list.reduce(into: [String]()) { if !$0.contains($1), !$1.hasPrefix(ToolsOptions.Tool.shortcutPrefix) { $0.append($1) } }
        case .within(let range): guard let number = value as? Double, range.contains(number) else { return nil }
        case .oneOf(let choices): guard let number = value as? Int, choices.contains(number) else { return nil }
        case .text(let choices): guard let text = value as? String, choices.contains(text) else { return nil }
        }
        // An option that cannot be read falls back to its default. The answer is used, never the raw value.
        guard let read = PreferenceValues().setting([path: value]).fields[path], (acceptsNull || !(read is NSNull)), (read as AnyObject).isEqual(value) else { return nil }
        return read
    }

    private static func activities(_ list: [Any]) -> [ActivityID] {
        list.prefix(64).compactMap { ($0 as? String).flatMap(ActivityID.init) }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// Without the identifiers of the Mac it came from. Each component once.
    private static func pages(_ value: Any?) -> [[String: String]]? {
        var seen: Set<ActivityID> = []
        let pages = (value as? [Any] ?? []).prefix(PreferenceValues.pageLimit).compactMap { page -> [String: String]? in
            guard let page = page as? [String: Any] else { return nil }
            let sides = activities([page["left"], page["right"]].compactMap { $0 }).filter { seen.insert($0).inserted }
            guard let left = sides.first else { return nil }
            var result = ["id": UUID().uuidString, "left": left.rawValue]
            if sides.count > 1 { result["right"] = sides[1].rawValue }
            return result
        }
        return pages.isEmpty ? nil : pages
    }
}

/// What a setup holds, in words.
extension SetupFile {
    /// Components whose options come along, in the order of the Library.
    var components: [(activity: ActivityID, count: Int)] {
        ActivityID.library.compactMap { activity in
            let count = fields.keys.filter(activity.owns).count
            return count == 0 ? nil : (activity, count)
        }
    }

    var generalCount: Int { fields.keys.filter { path in !Self.arrangement.contains(path) && !ActivityID.allCases.contains { $0.owns(path) } }.count }
}

extension ActivityID {
    /// Every component in the order of the Library.
    static let library = Category.allCases.flatMap { category in allCases.filter { $0.category == category } }
}
