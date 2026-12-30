import Foundation

struct ScriptOutput: Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case exited(Int32), timedOut, failedToStart

        var succeeded: Bool { self == .exited(0) }

        var title: String {
            switch self {
            case .exited(0): "Ready"
            case .exited(let code): "Exit \(code)"
            case .timedOut: "Timed out"
            case .failedToStart: "Could not start"
            }
        }

        var compactTitle: String {
            switch self {
            case .timedOut: "Timeout"
            case .failedToStart: "Failed"
            case .exited: title
            }
        }
    }

    struct Line: Equatable {
        let label: String
        var value: String?

        init(_ line: String) {
            if let bar = line.firstIndex(of: "|") {
                let left = line[..<bar].trimmingCharacters(in: .whitespaces)
                let right = line[line.index(after: bar)...].trimmingCharacters(in: .whitespaces)
                if !left.isEmpty, !right.isEmpty {
                    label = left
                    value = right
                    return
                }
            }
            label = line
        }
    }

    let text: String
    let status: Status
    let truncated: Bool

    init(text: String, status: Status, truncated: Bool = false) {
        var clean = text
            .replacingOccurrences(of: #"\x1B\[[0-?]*[ -/]*[@-~]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"[^\P{Cc}\t\r\n]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        while clean.last?.isNewline == true { clean.removeLast() }
        self.text = clean
        self.status = status
        self.truncated = truncated
    }

    var hero: String { String(text.prefix { !$0.isNewline }) }

    var details: [Line] {
        text.components(separatedBy: "\n").dropFirst().map(Line.init)
    }

    var gauge: Double? {
        guard let range = hero.range(of: #"^\s*[+-]?(?:\d+(?:\.\d+)?|\.\d+)(?=$|[\s%])"#, options: .regularExpression),
              let number = Double(hero[range].trimmingCharacters(in: .whitespaces)), number.isFinite else { return nil }
        return min(max(number / 100, 0), 1)
    }

    var firstLink: URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
            .first { ($0.scheme == "https" || $0.scheme == "http") && $0.host != nil }
    }

    static let demo = ScriptOutput(text: "68% used\nAvailable | 152 GB\nVolume | Macintosh HD", status: .exited(0))
}
