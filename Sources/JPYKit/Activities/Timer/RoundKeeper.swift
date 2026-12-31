import EventKit
import Observation

/// The calendar that takes finished rounds.
protocol RoundCalendar: Sendable {
    func access() async -> CalendarAccess
    /// Only to add events. macOS then uses the person's default calendar and shows jpy none of them.
    func requestAdding() async
    /// Also to read, without which nobody can choose a calendar.
    func requestAccess() async
    func calendars() async -> CalendarList
    /// Only with full access, because macOS asks for it as soon as something is read.
    func has(_ round: FinishedRound) async -> Bool
    func add(_ round: FinishedRound, to calendarID: String?) async throws
}

/// Puts rounds into a calendar, and knows what macOS allows.
@MainActor @Observable
final class RoundKeeper {
    /// nil until macOS has answered once.
    private(set) var access: CalendarAccess?
    /// nil without full access.
    private(set) var list: CalendarList?
    /// macOS showed no question, so System Settings is the only way left.
    private(set) var requestFailed = false
    /// About the last round, until the next one starts.
    var failure: RoundFailure?
    @ObservationIgnored private let calendar: any RoundCalendar

    init(_ calendar: any RoundCalendar) { self.calendar = calendar }

    func refresh() async {
        let answer = await calendar.access()
        list = answer == .granted ? await calendar.calendars() : nil
        access = answer
    }

    /// Asks only somebody who was never asked.
    func allowAdding() async {
        guard await calendar.access() == .notAsked else { return await refresh() }
        await calendar.requestAdding()
        await refresh()
        requestFailed = access == .notAsked
    }

    func allowChoosing() async {
        await calendar.requestAccess()
        await refresh()
        requestFailed = access != .granted
    }

    /// nil once the calendar has it.
    func keep(_ round: FinishedRound, in calendarID: String?) async -> RoundFailure? {
        let access = await calendar.access()
        if round.isSent {
            guard access == .granted else { return .unsure }
            if await calendar.has(round) { return nil }
        }
        guard access == .granted || access == .writeOnly else { return .noAccess }
        do {
            try await calendar.add(round, to: calendarID)
            return nil
        } catch {
            return error as? RoundFailure ?? .refused
        }
    }
}

/// For sample data and pictures. Asks macOS nothing and keeps nothing.
struct SampleRoundCalendar: RoundCalendar {
    var answer = CalendarAccess.granted

    func access() async -> CalendarAccess { answer }
    func requestAdding() async {}
    func requestAccess() async {}
    func calendars() async -> CalendarList {
        let account = CalendarAccount(id: "", kind: .iCloud, title: "iCloud")
        return CalendarList(sources: ["Focus", "Work"].map { CalendarSource(id: $0, title: $0, account: account, color: Theme.orange) }, defaultID: "Work")
    }
    func has(_ round: FinishedRound) async -> Bool { false }
    func add(_ round: FinishedRound, to calendarID: String?) async throws {}
}

extension EventReader: RoundCalendar {
    func requestAdding() async {
        // Remembers the answer from before, so the store starts over after a new one.
        _ = access()
        _ = try? await current.requestWriteOnlyAccessToEvents()
    }

    func has(_ round: FinishedRound) -> Bool {
        guard access() == .granted else { return false }
        let store = current, found = store.events(matching: store.predicateForEvents(withStart: round.start, end: round.end, calendars: nil))
        // Accounts keep whole seconds.
        func isSame(_ date: Date?, _ other: Date) -> Bool { date.map { abs($0.timeIntervalSince(other)) <= 1 } ?? false }
        return found.contains { $0.title == round.title && isSame($0.startDate, round.start) && isSame($0.endDate, round.end) }
    }

    func add(_ round: FinishedRound, to calendarID: String?) throws {
        let store = current
        // Never another calendar than the chosen one, which other people might see.
        let place = if let calendarID { store.calendars(for: .event).first { $0.calendarIdentifier == calendarID && $0.allowsContentModifications } } else { store.defaultCalendarForNewEvents }
        guard let place else { throw RoundFailure.calendarGone }
        do { try store.save(Self.event(for: round, in: place, of: store), span: .thisEvent, commit: true) } catch {
            // An event that failed stays in the store and would go along with the next one.
            store.reset()
            throw error
        }
    }

    static func event(for round: FinishedRound, in calendar: EKCalendar?, of store: EKEventStore) -> EKEvent {
        let event = EKEvent(eventStore: store)
        (event.calendar, event.title, event.startDate, event.endDate) = (calendar, round.title, round.start, round.end)
        event.availability = .free
        return event
    }
}
