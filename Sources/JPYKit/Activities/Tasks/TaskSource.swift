import Foundation

/// One place tasks come from.
protocol TaskSource: Sendable {
    var id: ConnectorID { get }
    /// Open tasks due by the end of today, and the lists tasks can be in.
    func today(_ query: TaskQuery) async throws -> TaskList
    func complete(_ item: TaskItem) async throws
    func undoComplete(_ item: TaskItem) async throws
    func move(_ item: TaskItem, to due: TaskDue, calendar: Calendar) async throws
    func add(_ draft: TaskDraft, to place: TaskPlace, calendar: Calendar) async throws
}

/// Never carries server text, so a token cannot reach the screen or a log.
enum TaskFailure: Error, Equatable {
    case refused, forbidden, missingToken, offline, unreadable, notFound, noList, fullList, repeats
    case rateLimited(until: Date)
    case server(status: Int)

    /// nil for a cancelled request, which is not worth telling anyone about.
    init?(_ error: any Error) {
        switch error {
        case let failure as TaskFailure: self = failure
        case is CancellationError: return nil
        case let error as URLError where error.code == .cancelled: return nil
        case is URLError: self = .offline
        default: self = .unreadable
        }
    }

    func text(for source: ConnectorID, calendar: Calendar = .current, locale: Locale = .current) -> String {
        switch self {
        case .refused: "\(source.title) refused the token. Replace it in Connections."
        case .forbidden: "\(source.title) did not allow that. Check the token in Connections."
        case .missingToken: "The \(source.title) token is missing. Add it in Connections."
        case .offline: "Could not reach \(source.title)."
        case .unreadable: "\(source.title) gave an unexpected answer."
        case .notFound: "\(source.title) no longer has this task."
        case .noList: "That list is gone. Choose another one."
        case .fullList: "That list is full. \(source.title) takes no more tasks in it."
        case .repeats: "This task repeats now. Change its date in \(source.title)."
        case .rateLimited(let until):
            "\(source.title) asked for a pause until \(until.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)))."
        case .server: "\(source.title) has a problem right now."
        }
    }
}
