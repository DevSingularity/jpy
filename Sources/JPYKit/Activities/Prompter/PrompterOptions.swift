/// What people can change about Prompter. Every value needs a default.
struct PrompterOptions: Codable, Equatable {
    enum TextSize: String, Codable, CaseIterable { case small, medium, large }
    enum ColumnWidth: String, Codable, CaseIterable { case narrow, medium, wide }
    enum LineSpacing: String, Codable, CaseIterable { case tight, normal, open }
    enum Highlight: String, Codable, CaseIterable { case word, line }

    /// What moves the text.
    enum Scrolling: CaseIterable {
        case steady
        /// While somebody talks, in any language.
        case speaking
        /// To the words that were said.
        case voice

        var title: String {
            switch self {
            case .steady: "Steady speed"
            case .speaking: "Move while I speak"
            case .voice: "Follow my voice"
            }
        }
    }

    static let countdowns = [0, 3, 5, 10]

    /// Off until someone asks for it, because they need the microphone.
    var followsVoice = false
    var movesWhileSpeaking = false
    var textSize = TextSize.medium
    var columnWidth = ColumnWidth.medium
    var lineSpacing = LineSpacing.normal
    var highlight = Highlight.word
    /// For glass in front of a camera.
    var isMirrored = false
    /// Seconds before the text moves.
    var countdown = 3
    var pausesOnHover = true
    /// For recording in takes. The text waits at the next part until somebody plays it.
    var stopsAfterParts = false
    /// Off, because the app in front does not get Page Up and Page Down while this is on.
    var usesClicker = false
    /// Used by the window. Some versions of macOS ignore it.
    var hidesFromScreenSharing = true

    var scrolling: Scrolling {
        get { followsVoice ? .voice : movesWhileSpeaking ? .speaking : .steady }
        set { (followsVoice, movesWhileSpeaking) = (newValue == .voice, newValue == .speaking) }
    }
}
