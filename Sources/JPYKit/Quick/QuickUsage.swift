import Foundation

/// What was run and how lately. Kept on this Mac.
struct QuickUsage: Codable, Equatable {
    struct Entry: Codable, Equatable {
        var weight: Double
        var date: Date
    }

    static let halfLife: TimeInterval = 14 * 86_400
    static let limit = 300

    private(set) var entries: [String: Entry] = [:]
    /// The last thing chosen for each typed query.
    private(set) var picks: [String: String] = [:]

    mutating func record(_ id: String, query: String, at date: Date) {
        entries[id] = Entry(weight: weight(of: id, at: date) + 1, date: date)
        if !query.isEmpty {
            if picks.count >= Self.limit, picks[query] == nil, let any = picks.keys.first { picks[any] = nil }
            picks[query] = id
        }
        if entries.count > Self.limit, let oldest = entries.min(by: { $0.value.date < $1.value.date })?.key { entries[oldest] = nil }
    }

    private func weight(of id: String, at date: Date) -> Double {
        guard let entry = entries[id] else { return 0 }
        return entry.weight * pow(0.5, max(0, date.timeIntervalSince(entry.date)) / Self.halfLife)
    }

    /// Added to a match score. Habit can reorder similar matches, not beat a much better one.
    func boost(_ id: String, query: String, at date: Date) -> Double {
        0.2 * (1 - exp(-weight(of: id, at: date) / 3)) + (picks[query] == id ? 0.3 : 0)
    }

    mutating func forget(_ id: String) {
        entries[id] = nil
        picks = picks.filter { $0.value != id }
    }

    func recent(_ count: Int) -> [String] {
        entries.sorted { ($0.value.date, $0.key) > ($1.value.date, $1.key) }.prefix(count).map(\.key)
    }
}
