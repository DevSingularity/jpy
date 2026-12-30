import Foundation

/// What another program says about its own work, from one file in jpy's folder.
struct ProgramProgress: Equatable, Identifiable, Sendable {
    enum State { case running, done, failed }

    /// The name of its file.
    let id: String
    let card: ScriptCard
    let progress: Double?
    let state: State
    /// When it was written last.
    let saved: Date
    /// When jpy lets go of it, whether or not the program is still there.
    let ends: Date
    var began: Date

    static let usualLife: TimeInterval = 3600, longestLife: TimeInterval = 86_400
    /// How long what is over stays in the list.
    static let kept: TimeInterval = 600

    var title: String { card.title ?? UntrustedText.line(String(id.dropLast(5)), limit: 60) ?? "Program" }
    /// Never 100% before it is done.
    var percent: String? { state == .running ? progress.map { (Double(Int(($0 * 1000).rounded() / 10)) / 100).formatted(.percent.precision(.fractionLength(0))) } : nil }

    var word: String {
        switch state {
        case .running: "Running"
        case .done: "Done"
        case .failed: "Failed"
        }
    }

    func seconds(at now: Date) -> Int { max(0, Int((state == .running ? now : saved).timeIntervalSince(began))) }
}

extension ProgramProgress {
    init?(id: String, data: Data, created: Date, saved: Date) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let card = ScriptCard(object) else { return nil }
        (self.id, self.card, self.saved, began) = (id, card, saved, min(created, saved))
        progress = ScriptCard.share(object["progress"])
        state = ScriptCard.isTrue(object["failed"]) ? .failed : ScriptCard.isTrue(object["done"]) ? .done : .running
        let life = Self.date(object["ends"]).map { min($0.timeIntervalSince(saved), Self.longestLife) }
        ends = saved.addingTimeInterval(state == .running ? life ?? Self.usualLife : Self.kept)
    }

    /// Seconds since 1970, as `date +%s` prints, or "2027-01-31T18:00:00Z".
    private static func date(_ value: Any?) -> Date? {
        ScriptCard.number(value).map(Date.init(timeIntervalSince1970:)) ?? (value as? String).flatMap { try? Date($0, strategy: .iso8601) }
    }
}

/// The one folder other programs write to. Only its own files are read, and nothing in them is ever run.
enum ProgressFiles {
    static let standard = NoteStore.defaultDirectory.appending(path: "live", directoryHint: .isDirectory)
    static let countLimit = 20

    /// The newest ones. Takes away what is over, so the folder stays small.
    static func read(_ folder: URL, now: Date = .now) -> [ProgramProgress] {
        var found: [ProgramProgress] = []
        eachFile(in: folder) { place, name in
            var info = stat()
            guard fstatat(place, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return }
            let saved = Date(info.st_mtimespec), age = now.timeIntervalSince(saved)
            guard age < ProgramProgress.longestLife else { unlinkat(place, name, 0); return }
            // From the future, such as after the clock was set back. It would never end.
            guard age > -60, let data = contents(of: name, in: place),
                  let entry = ProgramProgress(id: name, data: data, created: Date(info.st_birthtimespec), saved: min(saved, now)) else { return }
            if entry.ends > now { found.append(entry) } else { unlinkat(place, name, 0) }
        }
        return Array(found.sorted { ($0.saved, $0.id) > ($1.saved, $1.id) }.prefix(countLimit))
    }

    static func remove(_ name: String, in folder: URL) {
        eachFile(in: folder) { place, other in if other == name { unlinkat(place, name, 0) } }
    }

    /// Without the folder, `jpylive` and others know that nobody is looking. Anything else in it stays.
    static func close(_ folder: URL) {
        eachFile(in: folder) { place, name in unlinkat(place, name, 0) }
        rmdir(folder.path)
    }

    /// Everything goes through the open folder, so neither it nor a file can be a link to elsewhere.
    private static func eachFile(in folder: URL, _ body: (Int32, String) -> Void) {
        let place = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard place >= 0 else { return }
        guard let list = fdopendir(place) else { Darwin.close(place); return }
        defer { closedir(list) }
        var names: [String] = []
        while names.count < 500, let item = readdir(list) {
            let name = withUnsafeBytes(of: item.pointee.d_name) { String(decoding: $0.prefix(Int(item.pointee.d_namlen)), as: UTF8.self) }
            if name.hasSuffix(".json"), !name.hasPrefix(".") { names.append(name) }
        }
        names.forEach { body(place, $0) }
    }

    /// A pipe would wait for ever, and a link could lead anywhere.
    private static func contents(of name: String, in place: Int32) -> Data? {
        let file = openat(place, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= ScriptCard.sizeLimit else { return nil }
        return try? handle.read(upToCount: ScriptCard.sizeLimit)
    }
}

private extension Date {
    init(_ time: timespec) { self.init(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1e9) }
}
