/// What people can change about Prompter. Every value needs a default.
struct PrompterOptions: Codable, Equatable {
    enum TextSize: String, Codable, CaseIterable { case small, medium, large }
    enum ColumnWidth: String, Codable, CaseIterable { case narrow, medium, wide }
    enum LineSpacing: String, Codable, CaseIterable { case tight, normal, open }
    enum Highlight: String, Codable, CaseIterable { case word, line }

    static let countdowns = [0, 3, 5, 10]

    /// Off until someone asks for it, because it needs the microphone.
    var followsVoice = false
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
}
