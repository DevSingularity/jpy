import Foundation

/// "0.2.1", "v0.2" or "1.0-beta.2". Anything else is nil, so an odd tag never looks newer.
struct AppVersion: Comparable, Codable, CustomStringConvertible {
    let description: String
    private let numbers: [Int]
    private let suffix: String?

    init?(_ text: String) {
        guard let match = text.wholeMatch(of: #/v?(\d{1,9}(?:\.\d{1,9}){0,3})(?:-([0-9A-Za-z.-]+))?/#) else { return nil }
        numbers = match.1.split(separator: ".").compactMap { Int($0) }
        suffix = match.2.map(String.init)
        description = String(text.drop { $0 == "v" })
    }

    static let current = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap(AppVersion.init)

    static func == (a: Self, b: Self) -> Bool { !(a < b) && !(b < a) }

    static func < (a: Self, b: Self) -> Bool {
        for index in 0..<max(a.numbers.count, b.numbers.count) {
            let (left, right) = (a.number(index), b.number(index))
            if left != right { return left < right }
        }
        // A beta comes before the version it leads to.
        switch (a.suffix, b.suffix) {
        case (_?, nil): return true
        case (let left?, let right?): return left.compare(right, options: .numeric) == .orderedAscending
        default: return false
        }
    }

    private func number(_ index: Int) -> Int { index < numbers.count ? numbers[index] : 0 }
}
