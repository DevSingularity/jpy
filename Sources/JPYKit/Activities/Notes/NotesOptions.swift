import CoreGraphics

/// What people can change about Notes. Every value needs a default.
struct NotesOptions: Codable, Equatable {
    enum TextSize: String, Codable, CaseIterable {
        case standard, large, larger

        func points(_ size: ActivitySize) -> CGFloat {
            switch self {
            case .standard: size == .full ? 13 : 12
            case .large: 15
            case .larger: 18
            }
        }

        /// The next size in a direction, or the same one at the end.
        func stepped(by offset: Int) -> TextSize {
            let all = Self.allCases
            return all[min(max(all.firstIndex(of: self)! + offset, 0), all.count - 1)]
        }
    }

    enum Counter: String, Codable { case words, characters, nothing }

    var textSize = TextSize.standard
    var counter = Counter.words
    var checksSpelling = false
    /// Where the files are. nil for jpy's own folder.
    var folder: String?
    /// How the note of the day is named, written as in Obsidian.
    var dailyName = NoteName.daily
}
