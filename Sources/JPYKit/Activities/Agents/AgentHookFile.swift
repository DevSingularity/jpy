import Darwin
import Foundation

/// The settings file of one tool. Written only after a backup, and only when nobody changed it meanwhile.
struct AgentHookFile: Sendable {
    enum Problem: Error, Equatable {
        case noTool, unreadable, changed, notWritten

        var text: String {
            switch self {
            case .noTool: "Not found on this Mac. Start it once, then come back."
            case .unreadable: "jpy can’t read this file safely, so it leaves it alone. You can still copy the lines."
            case .changed: "The file changed at the same moment. Try again."
            case .notWritten: "The file could not be saved. Nothing was changed."
            }
        }
    }

    static let maximumSize = 4 * 1024 * 1024
    let url: URL
    let hooks: AgentHooks

    func state() throws -> AgentHooks.State {
        guard let data = try read() else { return .absent }
        return try readable { try hooks.state(of: data) }
    }

    /// Returns the backup, if there was something to back up.
    @discardableResult
    func add(now: Date = .now) throws -> URL? { try change(now: now) { try hooks.adding(to: $0 ?? Data("{}\n".utf8)) } }

    @discardableResult
    func remove(now: Date = .now) throws -> URL? { try change(now: now) { try $0.map(hooks.removing) } }

    private func read() throws -> Data? {
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.deletingLastPathComponent().path) else { throw Problem.noTool }
        guard manager.fileExists(atPath: url.path) else { return nil }
        guard let info = AgentLogInfo(url: target), info.size <= Self.maximumSize,
              let data = try? Data(contentsOf: target) else { throw Problem.unreadable }
        return data
    }

    /// Settings are often a link into a folder of dotfiles. The link stays, its target changes.
    private var target: URL { url.resolvingSymlinksInPath() }

    private func readable<T>(_ work: () throws -> T) throws -> T {
        do { return try work() } catch { throw Problem.unreadable }
    }

    private func change(now: Date, _ edit: (Data?) throws -> Data?) throws -> URL? {
        let old = try read()
        guard let new = try readable({ try edit(old) }), new != old else { return nil }
        let manager = FileManager.default
        let mode = old == nil ? 0o600 : (try? manager.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int) ?? 0o600
        let stamp = now.formatted(.verbatim("\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)-\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)",
                                            locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        var backup: URL?
        if let old {
            let place = URL(fileURLWithPath: "\(url.path).before-jpy-\(stamp)")
            guard write(old, to: place, mode: mode) else { throw Problem.notWritten }
            backup = place
        }
        let draft = target.deletingLastPathComponent().appending(path: ".jpy-\(UUID().uuidString)")
        defer { unlink(draft.path) }
        guard write(new, to: draft, mode: mode) else { throw Problem.notWritten }
        guard try read() == old else { throw Problem.changed }
        guard rename(draft.path, target.path) == 0 else { throw Problem.notWritten }
        return backup
    }

    /// Never writes over a file that is there.
    private func write(_ data: Data, to place: URL, mode: Int) -> Bool {
        let file = open(place.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        return (try? handle.write(contentsOf: data)) != nil && fchmod(file, mode_t(mode)) == 0 && (try? handle.synchronize()) != nil
    }
}
