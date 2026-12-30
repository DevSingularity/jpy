import Foundation

struct ScriptCommand: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var command: String
    /// nil runs it as often as the others.
    var minutes: Int?

    var title: String { name.isEmpty ? "Command" : name }
}

struct ScriptOptions: Codable, Equatable {
    enum Closed: String, Codable, CaseIterable {
        case output, exitStatus
        var title: String { self == .output ? "First line" : "Exit status" }
    }

    enum Click: String, Codable, CaseIterable {
        case copy, openLink, runAgain
        var title: String {
            switch self {
            case .copy: "Copy output"
            case .openLink: "Open link in output"
            case .runAgain: "Run again"
            }
        }
    }

    // nil preserves the command and interval saved before component settings existed.
    var commands: [ScriptCommand]?
    var selectedID: UUID?
    var minutes: Int?
    var colorsByExitStatus = true
    var closed = Closed.output
    var click = Click.copy
    /// Reads what other programs save in jpy's folder.
    var showsProgress = false
}
