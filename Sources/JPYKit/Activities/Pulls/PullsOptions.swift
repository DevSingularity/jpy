import Foundation

struct PullsOptions: Codable, Equatable {
    enum Closed: String, Codable, CaseIterable {
        case reviews, failures
        var title: String { self == .reviews ? "Waiting reviews" : "Failing checks" }
    }

    enum Order: String, Codable, CaseIterable {
        case recent, oldest, attention
        var title: String {
            switch self {
            case .recent: "Recently updated"
            case .oldest: "Oldest first"
            case .attention: "Needs attention"
            }
        }
    }

    // nil preserves the repository list saved before component settings existed.
    var scope: String?
    var hideDrafts = false
    var hideBots = true
    var closed = Closed.reviews
    var order = Order.recent
    var saysWhenChecksFinish = false
}

struct PullScope: Equatable {
    let names: [String]
    let isValid: Bool

    init(_ text: String) {
        let entries = text.split { $0.isWhitespace || $0 == "," }.map { $0.lowercased() }
        isValid = entries.allSatisfy { $0.range(of: #"^[a-z0-9-]+(?:/[a-z0-9_.-]+)?$"#, options: .regularExpression) != nil }
        names = Set(entries).sorted()
    }

    var search: String {
        guard !names.isEmpty else { return "" }
        let terms = names.flatMap { name in
            name.contains("/") ? ["repo:\(name)"] : ["org:\(name)", "user:\(name)"]
        }
        return " (" + terms.joined(separator: " OR ") + ")"
    }
}
