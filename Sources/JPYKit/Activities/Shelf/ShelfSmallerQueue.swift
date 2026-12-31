import Foundation
import Observation

/// Files that are being made smaller, one after another. Several video encoders at once wait for each other.
@MainActor @Observable
final class ShelfSmallerQueue {
    struct Job: Identifiable, Equatable {
        let id = UUID()
        let source: URL
        let purpose: ShelfSmaller.Purpose
        var isRunning = false
        /// nil while nobody knows how far it is. macOS does not tell for a PDF.
        var percent: Int?

        var name: String { UntrustedText.name(source.lastPathComponent) }
        var amount: String { percent.map { "\($0)%" } ?? (isRunning ? "Working" : "Waiting") }
    }

    /// What became of all of them.
    struct Outcome: Equatable {
        struct Left: Equatable {
            var name: String
            var trouble: ShelfSmaller.Trouble
        }

        /// Names of the new files.
        var made: [String] = []
        var before: Int64 = 0
        var after: Int64 = 0
        var left: [Left] = []

        var text: String {
            if left.isEmpty { return "\(Self.size(before)), now \(Self.size(after))" }
            return total == 1 ? left[0].trouble.text : "\(left.count) of \(total) left as \(left.count == 1 ? "it is" : "they are")"
        }
        var name: String { total == 1 ? made.first ?? left[0].name : "\(total) files" }
        var symbol: String { !left.isEmpty ? isProblem ? "exclamationmark.triangle.fill" : "equal.circle.fill" : "checkmark.circle.fill" }
        private var total: Int { made.count + left.count }
        /// Which file it was and why.
        var details: String { left.isEmpty ? text : left.prefix(5).map { "\($0.name): \($0.trouble.text)" }.joined(separator: "\n") }
        var isProblem: Bool { left.contains(where: \.trouble.isProblem) }

        static func size(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
    }

    private(set) var jobs: [Job] = []
    /// For a moment, at the end.
    private(set) var justDone: Outcome?
    var isWorking: Bool { !jobs.isEmpty }

    /// A new file, whole and in its place.
    @ObservationIgnored var onMade: (URL) -> Void = { _ in }
    @ObservationIgnored var onEnd: (Outcome) -> Void = { _ in }
    /// Nothing runs any more, and nothing is shown.
    @ObservationIgnored var onRest: () -> Void = {}
    @ObservationIgnored private let made: URL
    @ObservationIgnored private let work: URL
    @ObservationIgnored private let helper: URL?
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var outcome = Outcome()
    @ObservationIgnored private var runner: Task<Void, Never>?
    @ObservationIgnored private var process: ShelfSmallerProcess?
    @ObservationIgnored private var tick: Task<Void, Never>?

    init(made: URL, work: URL = FileManager.default.temporaryDirectory, helper: URL? = Bundle.main.executableURL, patience: Duration = .seconds(600)) {
        (self.made, self.work, self.helper, self.patience) = (made, work, helper, patience)
    }

    // MARK: Working

    func add(_ files: [URL], for purpose: ShelfSmaller.Purpose) {
        for file in files where !jobs.contains(where: { $0.source == file && $0.purpose == purpose }) { jobs.append(Job(source: file, purpose: purpose)) }
        guard runner == nil, isWorking else { return }
        tick?.cancel()
        justDone = nil
        runner = Task {
            while let job = jobs.first { await make(job) }
            runner = nil
            end()
        }
    }

    /// Also stops the one that runs. Its file is deleted before the next one starts.
    func cancel(_ id: Job.ID) {
        let isRunning = jobs.first { $0.id == id }?.isRunning == true
        jobs.removeAll { $0.id == id }
        if isRunning { process?.stop() }
    }

    func stop() {
        jobs.first { $0.isRunning }.map { cancel($0.id) }
        jobs = []
        outcome = Outcome()
        tick?.cancel()
        justDone = nil
    }

    private func make(_ job: Job) async {
        jobs[0].isRunning = true
        let result = await result(of: job)
        // Cancelled, so nobody wants to hear of it.
        guard let index = jobs.firstIndex(where: { $0.id == job.id }) else {
            if case .success(let file) = result { try? FileManager.default.removeItem(at: file.url) }
            return
        }
        switch result {
        case .success(let file):
            outcome.made.append(UntrustedText.name(file.url.lastPathComponent))
            outcome.before += file.before
            outcome.after += file.after
            onMade(file.url)
        case .failure(let trouble): outcome.left.append(.init(name: job.name, trouble: trouble))
        }
        jobs.remove(at: index)
    }

    private func result(of job: Job) async -> Result<(url: URL, before: Int64, after: Int64), ShelfSmaller.Trouble> {
        guard let helper else { return .failure(.failed) }
        guard ShelfSmaller.size(of: job.source) != nil else { return .failure(.gone) }
        let folder = ShelfSmallerProcess.folder(in: work), process = ShelfSmallerProcess()
        defer { try? FileManager.default.removeItem(at: folder) }
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return .failure(.diskFull) }
        self.process = process
        let trouble = await process.run(job.purpose, from: job.source, in: folder, helper: helper, patience: patience) { [weak self] percent in
            guard let self, let index = jobs.firstIndex(where: { $0.id == job.id }), jobs[index].percent != percent else { return }
            jobs[index].percent = percent
        }
        self.process = nil
        guard let before = ShelfSmaller.size(of: job.source) else { return .failure(.gone) }
        if let trouble { return .failure(trouble) }
        let name = job.source.deletingPathExtension().lastPathComponent + " small", made = made
        return await Task.detached { Self.place(folder, named: name, in: made) }.value.map { ($0, before, ShelfSmaller.size(of: $0) ?? 0) }
    }

    /// At launch, before anything can be on its way there.
    func tidy() async {
        let made = made
        await Task.detached { Self.removeRests(in: made) }.value
    }

    /// One after another, so what is found here is from a Mac that lost power, or from a jpy that was quit.
    private nonisolated static func removeRests(in made: URL) {
        for old in (try? FileManager.default.contentsOfDirectory(atPath: made.path)) ?? [] where old.hasPrefix(".\(ShelfSmallerProcess.prefix)") { try? FileManager.default.removeItem(at: made.appending(path: old)) }
    }

    /// Pictures can be on another disk, where moving means copying and a half file could stay behind. So it gets its name last.
    private nonisolated static func place(_ folder: URL, named name: String, in made: URL) -> Result<URL, ShelfSmaller.Trouble> {
        guard let file = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first(where: { $0.lastPathComponent.hasPrefix("out.") }) else { return .failure(.failed) }
        removeRests(in: made)
        let near = made.appending(path: ".\(folder.lastPathComponent)")
        defer { try? FileManager.default.removeItem(at: near) }
        do {
            try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: file, to: near)
            return .success(try ShelfMade.place(named: name, type: file.pathExtension, in: made) { try FileManager.default.moveItem(at: near, to: $0) })
        } catch CocoaError.fileWriteOutOfSpace { return .failure(.diskFull) } catch { return .failure(.failed) }
    }

    private func end() {
        let ended = outcome
        outcome = Outcome()
        guard ended != Outcome() else { return onRest() }
        justDone = ended
        onEnd(ended)
        tick = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            justDone = nil
            onRest()
        }
    }

    // MARK: Showing

    var compact: CompactItem? {
        func item(_ symbol: String, _ text: String, _ spoken: String, progress: Double? = nil) -> CompactItem {
            CompactItem(activity: .shelf, symbol: symbol, tint: ActivityID.shelf.tint, text: text, progress: progress, isUnderWay: true, spoken: spoken)
        }
        guard let first = jobs.first else {
            guard let justDone else { return nil }
            if justDone.made.isEmpty { return item(justDone.symbol, justDone.isProblem ? "Not done" : "Not smaller", justDone.details) }
            return item("checkmark.circle.fill", Outcome.size(justDone.after), "\(justDone.name), \(justDone.details)")
        }
        let done = outcome.made.count + outcome.left.count, total = done + jobs.count
        let what = total == 1 ? "Making \(first.name) smaller" : "Making \(total) files smaller"
        // Of several, each one that is over is progress too.
        guard let share = total == 1 ? first.percent : (done * 100 + (first.percent ?? 0)) / total else { return item(Self.symbol, first.amount, what) }
        return item(Self.symbol, "\(share)%", "\(what), \(share)%", progress: Double(share) / 100)
    }

    static let symbol = "arrow.down.right.and.arrow.up.left"

    func loadDemo(_ jobs: [Job] = [], justDone: Outcome? = nil) { (self.jobs, self.justDone) = (jobs, justDone) }
}
