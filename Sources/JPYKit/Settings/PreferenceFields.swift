import Foundation

/// Preferences by path, such as "calmMotion" or "timerOptions.endSound". Lets setups and resets work with any option, also ones added later.
typealias PreferenceFields = [String: Any]

extension PreferenceValues {
    /// Complete: an optional without a value is NSNull, so copying fields can also clear one.
    var fields: PreferenceFields {
        guard let object = Preferences.object(self) else { return [:] }
        return Mirror(reflecting: self).children.reduce(into: [:]) { result, child in
            guard let key = child.label else { return }
            guard key.hasSuffix("Options"), let options = object[key] as? [String: Any] else { return result[key] = object[key] ?? NSNull() }
            for option in Mirror(reflecting: child.value).children {
                if let name = option.label { result["\(key).\(name)"] = options[name] ?? NSNull() }
            }
        }
    }

    /// Unknown paths are ignored.
    func setting(_ changes: PreferenceFields) -> PreferenceValues {
        let all = fields
        var object: [String: Any] = [:]
        for (path, value) in all.merging(changes.filter { all[$0.key] != nil }, uniquingKeysWith: { $1 }) {
            guard let dot = path.firstIndex(of: ".") else { object[path] = value; continue }
            var options = object[String(path[..<dot])] as? [String: Any] ?? [:]
            options[String(path[path.index(after: dot)...])] = value
            object[String(path[..<dot])] = options
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return self }
        return Preferences.decode(data)
    }

    /// What people added or wrote themselves, how long things are kept, and what fits this Mac.
    /// No setup and no reset touches these, so nothing gets lost by switching.
    static let personal: Set<String> = [
        "places", "placeIndex", "weatherOptions.placeNames", "clocks", "clocksOptions.places", "clocksOptions.homeName", "clocksOptions.homeLabel", "clocksOptions.homeHours",
        "clipboardDays", "clipboardIgnoredApps", "clipboardOptions.limit", "clipboardOptions.groups", "clipboardOptions.pasteOffer", "shelfOptions.clearsAfterDays", "captureOptions.kept",
        "scriptCommand", "scriptOptions.commands", "scriptOptions.selectedID", "pullsRepositories", "pullsOptions.scope", "devicesOptions.names", "timerOptions.presets", "timerOptions.keepsRounds", "timerOptions.roundCalendar", "notesOptions.folder", "notesOptions.dailyName",
        "quickShortcut", "clipboardShortcut", "clipboardOptions.pasteNextShortcut", "actionShortcuts", "searchHandles", "checksForUpdates", "windowsOptions.shortcuts", "captureOptions.shortcuts", "standaloneOptions.shortcuts", "notchHeightAdjustment", "flatHeight",
        "setups", "activeSetup", "setupVisit",
    ]
}

extension ActivityID {
    private var preferenceKeys: [String] {
        let more: [String] = switch self {
        case .calendar: ["hiddenCalendars", "newEventCalendar"]
        case .weather: ["temperatureUnit"]
        case .timer: ["timerSound", "focusMinutes", "breakMinutes"]
        case .clipboard: ["pastesDirectly"]
        case .prompter: ["prompterSpeed"]
        case .script: ["scriptMinutes"]
        default: []
        }
        return ["\(rawValue)Options"] + more
    }

    func owns(_ path: String) -> Bool { preferenceKeys.contains { path == $0 || path.hasPrefix($0 + ".") } }
}

extension PreferenceValues {
    /// The options of one component that differ from their defaults, as they are now.
    func customized(_ activity: ActivityID) -> PreferenceFields {
        let defaults = PreferenceValues().fields
        return fields.filter { path, value in
            activity.owns(path) && !Self.personal.contains(path) && !(value as AnyObject).isEqual(defaults[path])
        }
    }

    /// Where it shows stays as it is.
    mutating func reset(_ activity: ActivityID) {
        let changed = customized(activity)
        self = setting(PreferenceValues().fields.filter { changed[$0.key] != nil })
        appearanceOptions.componentColours[activity] = nil
    }
}
