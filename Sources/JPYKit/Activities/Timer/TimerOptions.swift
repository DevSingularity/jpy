import Foundation

/// A pair of focus and break lengths under a name.
struct FocusPreset: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var focus: Int
    var rest: Int

    /// Starting points, offered in this order as presets are added.
    static let ideas = [("Deep work", 50, 10), ("Classic", 25, 5), ("Short", 15, 3), ("Long haul", 90, 20)]

    var title: String {
        let name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "\(focus)/\(rest)" : name
    }
}

/// What people can change about Timer. Every value needs a default.
struct TimerOptions: Codable, Equatable {
    enum ClosedText: String, Codable, CaseIterable {
        case timeLeft, endTime, nameAndTime

        var name: String {
            switch self {
            case .timeLeft: "Time left"
            case .endTime: "End time"
            case .nameAndTime: "Name of the round and time left"
            }
        }
    }

    static let presetLimit = 4
    /// Comes with every Mac.
    static let sounds = ["Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero", "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink"]

    var presets: [FocusPreset] = []
    /// Focus rounds before a long break. Zero means never.
    var longBreakEvery = 4
    var longBreakMinutes = 15
    var startsBreaks = true
    /// Alerts that can wait come after the focus round.
    var holdsAlerts = true
    var endSound = "Glass"
    var closedText = ClosedText.timeLeft
    /// Finished rounds become events.
    var keepsRounds = false
    /// By identifier. nil is where macOS puts new events.
    var roundCalendar: String?
}

extension TimerOptions {
    func isLongBreak(after rounds: Int) -> Bool {
        longBreakEvery > 0 && rounds > 0 && rounds.isMultiple(of: longBreakEvery)
    }

    mutating func addPreset() {
        guard presets.count < Self.presetLimit else { return }
        let idea = FocusPreset.ideas.first { idea in !presets.contains { $0.name == idea.0 } } ?? FocusPreset.ideas[0]
        presets.append(FocusPreset(name: idea.0, focus: idea.1, rest: idea.2))
    }
}
