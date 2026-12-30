import AppKit
import Observation

/// Takes fonts, colours and links out of the copied text.
@MainActor @Observable
final class PlainText {
    enum Result: Equatable {
        case cleaned, alreadyPlain, noText

        var text: String {
            switch self {
            case .cleaned: "Formatting removed"
            case .alreadyPlain: "Already plain"
            case .noText: "No text copied"
            }
        }
    }

    private(set) var result: Result?

    @ObservationIgnored private let given: NSPasteboard?
    @ObservationIgnored private lazy var pasteboard = given ?? Clipboard.general
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var confirmation: Task<Void, Never>?

    init(pasteboard: NSPasteboard? = nil) { given = pasteboard }

    func clean() {
        guard !isDemo else { return }
        result = Self.clean(pasteboard)
        confirmation?.cancel()
        confirmation = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { self?.result = nil }
        }
    }

    private static let styled: Set<NSPasteboard.PasteboardType> = [.rtf, .rtfd, .html]

    /// A copied file carries its name as text, and a password must keep the mark that hides it from clipboard histories.
    private static func isUntouched(_ types: Set<NSPasteboard.PasteboardType>) -> Bool {
        types.contains(.fileURL) || ClipboardReader.isPrivate(Array(types.subtracting([Paster.ownType])))
    }

    static func clean(_ pasteboard: NSPasteboard) -> Result {
        let types = Set(pasteboard.types ?? [])
        guard !isUntouched(types), let text = pasteboard.string(forType: .string), !text.isEmpty else { return .noText }
        guard !types.isDisjoint(with: styled) else { return .alreadyPlain }
        Clipboard.write(to: pasteboard) { $0.setString(text, forType: .string) }
        return .cleaned
    }

    func loadDemo() { isDemo = true }
}
