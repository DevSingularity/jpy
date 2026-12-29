import Foundation

/// What people can change about Capture. Every value needs a default.
struct CaptureOptions: Codable, Equatable {
    enum Destination: String, Codable, CaseIterable { case clipboard, shelf, folder }
    enum Format: String, Codable, CaseIterable {
        case png, jpeg

        var fileExtension: String { self == .png ? "png" : "jpg" }
    }

    static let delays = [0, 3, 5, 10]
    static let keepChoices = [0, 5, 10, 20]

    /// Left off the tile. Search and shortcuts still reach them.
    var hidden: Set<CaptureAction> = []
    /// Turns lines that were only broken to fit back into paragraphs.
    var joinsLines = false
    var hasSound = true
    var destination = Destination.clipboard
    /// nil is the Pictures folder.
    var folder: String?
    var format = Format.png
    /// Pictures kept on the tile.
    var kept = 10
    /// Only a picture of the whole screen can have it.
    var includesPointer = false
    /// Seconds before a picture. Text and codes never wait.
    var delay = 0
    /// Empty until someone records one.
    var shortcuts: [CaptureAction: HotKey] = [:]

    var shown: [CaptureAction] { CaptureAction.allCases.filter { !hidden.contains($0) } }

    /// One always stays, so the tile has something to do.
    mutating func set(_ action: CaptureAction, shown isShown: Bool) {
        if isShown { hidden.remove(action) } else if shown.count > 1 { hidden.insert(action) }
    }

    /// Off, then longer and longer, then off again.
    mutating func nextDelay() { delay = Self.delays.first { $0 > delay } ?? 0 }

    var folderURL: URL { folder.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? .picturesDirectory }
}
