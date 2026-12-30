import Foundation
import Observation

/// One file on its way, as the program that fetches it tells macOS.
struct Download: Identifiable, Equatable {
    let id: UUID
    var name: String
    /// In whole percent, so a screen changes a hundred times at most. nil while nobody knows how large it will be.
    var percent: Int?
    /// "42%", or how much there is.
    var amount: String
    var canCancel = false

    var fraction: Double? { percent.map { Double($0) / 100 } }

    /// What browsers call a file they have not finished.
    private static let unfinished: Set<String> = ["crdownload", "download", "part", "opdownload"]

    static func isUnfinished(_ file: URL) -> Bool { unfinished.contains(file.pathExtension.lowercased()) }

    /// Where it will be once it is whole.
    static func place(of file: URL) -> URL { isUnfinished(file) ? file.deletingPathExtension() : file }

    static func name(of file: URL?) -> String {
        guard let file else { return "Download" }
        let name = place(of: file).lastPathComponent
        // Chrome does not say more until it has looked at the file.
        return isUnfinished(file) && name.hasPrefix("Unconfirmed ") ? "Download" : UntrustedText.name(name)
    }
}

/// Follows downloads through what browsers publish to macOS for one folder. Nothing runs in between, and the folder is never searched.
@MainActor @Observable
final class Downloads {
    private(set) var coming: [Download] = []
    /// The last one that arrived, for a moment.
    private(set) var justDone: String?
    /// macOS does not let jpy see the folder.
    private(set) var isRefused = false

    /// A finished file, ready to use.
    @ObservationIgnored var onArrival: (URL) -> Void = { _ in }
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let canRead: @Sendable (URL) -> Bool
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var subscription: Any?
    @ObservationIgnored private var news: FinishedNews?
    @ObservationIgnored private var running: [UUID: (progress: Progress, watch: NSKeyValueObservation)] = [:]
    /// Files that are whole but do not have their last name yet.
    @ObservationIgnored private var awaited: Set<URL> = []
    @ObservationIgnored private var tick: Task<Void, Never>?

    /// Any program can publish as many as it likes.
    private static let limit = 20
    /// Finished files that wait on the shelf.
    nonisolated static let kept = 4

    init(folder: URL = .downloadsDirectory, canRead: @escaping @Sendable (URL) -> Bool = Downloads.canRead) {
        (self.folder, self.canRead) = (folder, canRead)
    }

    // MARK: Following

    var isFollowing: Bool { subscription != nil }

    func start() {
        guard !isWanted else { return }
        isWanted = true
        look()
    }

    func stop() {
        isWanted = false
        subscription.map(Progress.removeSubscriber)
        tick?.cancel()
        (subscription, news, running, awaited) = (nil, nil, [:], [])
        (coming, justDone, isRefused) = ([], nil, false)
    }

    /// Nothing tells when somebody allows the folder in System Settings.
    func lookAgain() { if isRefused { look() } }

    /// The first time macOS asks the person, and whoever looks waits for the answer. So this is not done on the main thread.
    private func look() {
        Task {
            let isAllowed = await withCheckedContinuation { answer in
                DispatchQueue.global().async { [folder, canRead] in answer.resume(returning: canRead(folder)) }
            }
            guard isWanted, subscription == nil else { return }
            isRefused = !isAllowed
            if isAllowed { subscribe() }
        }
    }

    nonisolated static func canRead(_ folder: URL) -> Bool {
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY)
        if descriptor >= 0 { close(descriptor) }
        return descriptor >= 0
    }

    private func subscribe() {
        subscription = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            let id = UUID()
            Self.onMain { self?.began(progress, id) }
            return { Self.onMain { self?.ended(id) } }
        }
        news = FinishedNews { [weak self] in self?.arrived($0) }
    }

    /// macOS does not promise a thread.
    private nonisolated static func onMain(_ act: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated(act) }
    }

    func cancel(_ id: Download.ID) { running[id]?.progress.cancel() }

    // MARK: One download

    private func began(_ progress: Progress, _ id: UUID) {
        let kind = progress.userInfo[.fileOperationKindKey].map { ($0 as? Progress.FileOperationKind)?.rawValue ?? "\($0)" }
        guard isWanted, running.count < Self.limit, [Progress.FileOperationKind.downloading, .receiving].map(\.rawValue).contains(kind) else { return }
        running[id] = (progress, progress.observe(\.completedUnitCount) { [weak self] _, _ in Self.onMain { self?.moved(id) } })
        coming.append(Self.read(progress, id))
    }

    private func moved(_ id: UUID) {
        guard let progress = running[id]?.progress, let index = coming.firstIndex(where: { $0.id == id }) else { return }
        let now = Self.read(progress, id)
        if coming[index] != now { coming[index] = now }
    }

    /// Also when the program was cancelled or crashed. Only a whole file leaves something behind.
    private func ended(_ id: UUID) {
        guard let progress = running.removeValue(forKey: id)?.progress else { return }
        coming.removeAll { $0.id == id }
        let total = progress.totalUnitCount
        guard !progress.isCancelled, total <= 0 || progress.completedUnitCount >= total, let file = progress.userInfo[.fileURLKey] as? URL else { return }
        let place = Download.place(of: file)
        guard !arrived(place) else { return }
        // Browsers give a file its name after the last byte.
        awaited.insert(place)
        Task {
            try? await Task.sleep(for: .seconds(2))
            if awaited.remove(place) != nil { arrived(place) }
        }
    }

    private static func read(_ progress: Progress, _ id: UUID) -> Download {
        let (done, total) = (max(0, progress.completedUnitCount), progress.totalUnitCount)
        let percent = total > 0 ? Int(min(1, Double(done) / Double(total)) * 100) : nil
        return Download(id: id, name: Download.name(of: progress.userInfo[.fileURLKey] as? URL), percent: percent,
                        amount: percent.map { "\($0)%" } ?? done.formatted(.byteCount(style: .file)), canCancel: progress.isCancellable && !progress.isCancelled)
    }

    /// Any program can say this too, so only a real file right in the folder counts. False while it is not there.
    @discardableResult
    func arrived(_ file: URL) -> Bool {
        let name = file.lastPathComponent, attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let isWhole = attributes?[.type] as? FileAttributeType == .typeDirectory || attributes?[.type] as? FileAttributeType == .typeRegular && attributes?[.size] as? Int ?? 0 > 0
        guard isWanted, isWhole, !name.hasPrefix("."), !Download.isUnfinished(file),
              file.deletingLastPathComponent().resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path else { return false }
        awaited.remove(file)
        onArrival(file)
        justDone = Download.name(of: file)
        tick?.cancel()
        tick = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { justDone = nil }
        }
        return true
    }

    // MARK: Showing

    var compact: CompactItem? {
        func item(_ symbol: String, _ text: String, _ spoken: String, progress: Double? = nil) -> CompactItem {
            CompactItem(activity: .shelf, symbol: symbol, tint: ActivityID.shelf.tint, text: text, progress: progress, isUnderWay: true, spoken: spoken)
        }
        guard let first = coming.first else { return justDone.map { item("checkmark.circle.fill", "Done", "\($0) is here") } }
        let what = coming.count == 1 ? "Downloading \(first.name)" : "\(coming.count) downloads", known = coming.compactMap(\.percent)
        guard !known.isEmpty else { return item("arrow.down", first.amount, "\(what), \(first.amount)") }
        let share = known.reduce(0, +) / known.count
        return item("arrow.down", "\(share)%", "\(what), \(share)%", progress: Double(share) / 100)
    }

    func loadDemo(_ coming: [Download] = [], justDone: String? = nil, isRefused: Bool = false) {
        (self.coming, self.justDone, self.isRefused) = (coming, justDone, isRefused)
    }
}

/// Browsers also announce a finished file, with its last name, so that the Dock can bounce.
private final class FinishedNews: NSObject {
    private let onFile: @MainActor (URL) -> Void

    init(onFile: @escaping @MainActor (URL) -> Void) {
        self.onFile = onFile
        super.init()
        // At once, because macOS holds these back from an app that is not in front, and jpy never is.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(heard), name: Notification.Name("com.apple.DownloadFileFinished"), object: nil, suspensionBehavior: .deliverImmediately)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    @objc private func heard(_ note: Notification) {
        guard let path = note.object as? String, path.hasPrefix("/"), path.utf8.count < 2000 else { return }
        DispatchQueue.main.async { [onFile] in MainActor.assumeIsolated { onFile(URL(fileURLWithPath: path)) } }
    }
}
