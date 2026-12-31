import AppKit
import AVFoundation
import Observation
import UniformTypeIdentifiers

@MainActor @Observable
final class FeedbackModel {
    struct Attachment: Identifiable, Equatable {
        enum State: Equatable { case working, ready, failed(String) }

        let id = UUID()
        var kind: FeedbackMedia.Kind
        var name: String?
        var state = State.working
        var preview: CGImage?
        /// The file it comes from, until the copy is made. The draft keeps it, so quitting meanwhile loses nothing.
        var original: URL?
    }

    /// Everything that reaches out of the panel. Replaced in tests.
    struct World {
        var open: (URL) -> Bool = { NSWorkspace.shared.open($0) }
        var pasteboard: () -> NSPasteboard = { Clipboard.general }
        var details: () -> FeedbackDetails = { .sample }
        /// jpy's open panel with sample data, as PNG.
        var drawPanel: () async -> Data? = { nil }
        var email: @MainActor (_ address: String, _ subject: String, _ text: String, _ files: [URL]) -> Bool = FeedbackEmail.compose
        var emailAddress = FeedbackEmail.address
    }

    private(set) var draft: FeedbackDraft
    private(set) var attachments: [Attachment] = []
    /// Why something was not added or did not open.
    private(set) var problem: String?
    /// Why the draft would be gone after quitting. Cleared by the next save that works.
    private(set) var saveProblem: String?
    /// False for a moment after handing over, because the button that throws the draft away takes the place of the one just clicked.
    private(set) var canFinish = true
    private(set) var details: [String]

    @ObservationIgnored private let store: FeedbackStore
    @ObservationIgnored private let world: World
    @ObservationIgnored private var work: [UUID: Task<Result<String, any Error>, Never>] = [:]
    /// The newest of each kind, which the next one waits for.
    @ObservationIgnored private var latest: [FeedbackMedia.Kind: Task<Result<String, any Error>, Never>] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?

    init(store: FeedbackStore = FeedbackStore(), world: World = World()) {
        (self.store, self.world) = (store, world)
        details = world.details().lines
        draft = store.load()
        for name in draft.files where FeedbackMedia.kind(of: store.url(name)) != nil {
            let item = Attachment(kind: FeedbackMedia.kind(of: store.url(name))!, name: name, state: .ready)
            attachments.append(item)
            showPreview(of: item.id)
        }
        guard let unfinished = draft.unfinished else { return }
        store.removeLeftovers(besides: draft.files)
        for left in unfinished { goOn(with: left) }
    }

    /// jpy quit before this one was copied.
    private func goOn(with left: FeedbackDraft.Unfinished) {
        let index = min(max(left.index, 0), attachments.count)
        guard FileManager.default.fileExists(atPath: left.original.path) else {
            let reason = "\(left.original.lastPathComponent) is not where it was when jpy quit, so it could not be added. Choose it again."
            return attachments.insert(Attachment(kind: FeedbackMedia.kind(of: left.original) ?? .video, state: .failed(reason), original: left.original), at: index)
        }
        add(left.original, at: index)
    }

    /// The panel comes to the front, maybe days after it was made.
    func opened() { details = world.details().lines }

    /// Fixed samples for pictures of the panel, never on disk.
    func loadDemo(_ sample: FeedbackDraft, files: [(kind: FeedbackMedia.Kind, preview: CGImage?)] = []) {
        draft = sample
        attachments = files.enumerated().map { Attachment(kind: $1.kind, name: "\($1.kind.rawValue)-\($0 + 1)", state: .ready, preview: $1.preview) }
    }

    // MARK: Writing

    var kind: FeedbackKind { get { draft.kind } set { draft.kind = newValue; saveSoon() } }
    var text: String { get { draft.text } set { draft.text = newValue; saveSoon() } }
    var addsDetails: Bool { get { draft.addsDetails } set { draft.addsDetails = newValue; saveSoon() } }

    var isWorking: Bool { attachments.contains { $0.state == .working } }
    var canSend: Bool { !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isWorking }
    var offersEmail: Bool { !world.emailAddress.isEmpty }

    /// Opened from a note about something that failed. What somebody already wrote stays.
    func begin(_ failure: String) {
        if draft.isEmpty { (draft.kind, draft.text) = (.bug, "\(failure).\n") }
        saveSoon()
    }

    private func saveSoon() {
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { save() }
        }
    }

    /// Also when the panel closes or jpy quits.
    func save() {
        saving?.cancel()
        draft.files = attachments.filter { $0.state == .ready }.compactMap(\.name)
        let unfinished = attachments.enumerated().compactMap { index, item in item.original.map { FeedbackDraft.Unfinished(index: index, original: $0) } }
        draft.unfinished = unfinished.isEmpty ? nil : unfinished
        // What is being made is already in the folder.
        guard !draft.isEmpty || isWorking else { return store.clear() }
        do {
            try store.save(draft)
            saveProblem = nil
        } catch { saveProblem = "This is not kept if you quit. \(error.localizedDescription)" }
    }

    // MARK: Pictures and videos

    func add(_ urls: [URL]) {
        problem = nil
        for url in urls { add(url, at: attachments.count) }
    }

    private func add(_ url: URL, at index: Int) {
        switch FeedbackMedia.kind(of: url) {
        case .picture: add(.picture, from: url, at: index) { store in
            try Self.write(FeedbackMedia.picture(Data(contentsOf: url)), to: store)
        }
        case .video: add(.video, from: url, at: index) { store in
            let place = try Self.holdPlace(in: store)
            defer { try? FileManager.default.removeItem(at: place) }
            return "\(place.lastPathComponent).\(try await FeedbackVideo.make(from: url, to: place))"
        }
        case nil: problem = FeedbackMedia.Problem.unsupported.errorDescription
        }
    }

    func add(picture data: Data) {
        problem = nil
        add(.picture) { store in try Self.write(FeedbackMedia.picture(data), to: store) }
    }

    func addPanel() {
        problem = nil
        add(.picture) { [world] store in
            guard let data = await world.drawPanel() else { throw FeedbackMedia.Problem.unsupported }
            return try Self.write((data, "png"), to: store)
        }
    }

    /// True when the pasteboard had something to add.
    func paste(from board: NSPasteboard? = nil) -> Bool {
        let board = board ?? world.pasteboard()
        // Also a file that cannot be added, because the text would get its path.
        let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !files.isEmpty { add(files); return true }
        // A copied cell or page brings a picture of its text.
        guard board.string(forType: .string) == nil, let data = board.data(forType: .png) ?? board.data(forType: .tiff) else { return false }
        add(picture: data)
        return true
    }

    func remove(_ id: UUID) {
        guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        work.removeValue(forKey: id)?.cancel()
        if let name = attachments.remove(at: index).name { try? FileManager.default.removeItem(at: store.url(name)) }
        saveSoon()
    }

    private nonisolated static func write(_ picture: (data: Data, type: String), to store: FeedbackStore) throws -> String {
        // Two at once would pick the same name.
        try naming.withLock {
            let name = store.newName(.picture, picture.type)
            try picture.data.write(to: store.url(name), options: .withoutOverwriting)
            return name
        }
    }

    /// An empty file with the name of the next video, because making one takes a while.
    private nonisolated static func holdPlace(in store: FeedbackStore) throws -> URL {
        try naming.withLock {
            let place = store.url((store.newName(.video, "mp4") as NSString).deletingPathExtension)
            try Data().write(to: place)
            return place
        }
    }

    private nonisolated static let naming = NSLock()

    private func add(_ kind: FeedbackMedia.Kind, from original: URL? = nil, at index: Int? = nil, make: @escaping @Sendable (FeedbackStore) async throws -> String) {
        let item = Attachment(kind: kind, original: original), store = store
        attachments.insert(item, at: index ?? attachments.count)
        saveSoon()
        // One after another. As many videos at once as the Mac has cores wait for each other forever.
        let making = Task.detached(priority: .userInitiated) { [before = latest[kind]] () -> Result<String, any Error> in
            _ = await before?.value
            do {
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
                return .success(try await make(store))
            } catch { return .failure(error) }
        }
        (work[item.id], latest[kind]) = (making, making)
        Task {
            let result = await making.value
            work[item.id] = nil
            guard let index = attachments.firstIndex(where: { $0.id == item.id }) else {
                // Removed while it was being made.
                if case .success(let name) = result { try? FileManager.default.removeItem(at: store.url(name)) }
                return
            }
            attachments[index].original = nil
            switch result {
            case .success(let name):
                (attachments[index].name, attachments[index].state) = (name, .ready)
                showPreview(of: item.id)
            case .failure(let error): attachments[index].state = .failed(Self.reason(error))
            }
            save()
        }
    }

    private static func reason(_ error: any Error) -> String {
        if let problem = error as? FeedbackMedia.Problem { return problem.errorDescription ?? "" }
        let isFull = (error as? CocoaError)?.code == .fileWriteOutOfSpace || (error as? AVError)?.code == .diskFull
        return isFull ? "This Mac has no space left for a copy of this." : "This could not be read."
    }

    private func showPreview(of id: UUID) {
        guard let name = attachments.first(where: { $0.id == id })?.name else { return }
        let url = store.url(name)
        Task {
            let image = await FeedbackMedia.preview(url)
            if let index = attachments.firstIndex(where: { $0.id == id }) { attachments[index].preview = image }
        }
    }

    // MARK: Sending

    private var sentDetails: [String] { draft.kind == .bug && draft.addsDetails ? details : [] }

    /// What goes along, in the order it was added.
    var files: [URL] {
        let whole = store.url(FeedbackIssue.textFile)
        return attachments.filter { $0.state == .ready }.compactMap(\.name).map(store.url) + (FileManager.default.fileExists(atPath: whole.path) ? [whole] : [])
    }

    func openGitHub() {
        guard canSend else { return }
        problem = nil
        let issue = FeedbackIssue(kind: draft.kind, text: draft.text, details: sentDetails), whole = store.url(FeedbackIssue.textFile)
        try? FileManager.default.removeItem(at: whole)
        if issue.isShortened {
            do {
                try FileManager.default.createDirectory(at: store.folder, withIntermediateDirectories: true)
                try Data(draft.text.utf8).write(to: whole, options: .atomic)
            } catch { return problem = "The text is too long for the address, and could not be written to a file. \(error.localizedDescription)" }
        }
        guard world.open(issue.url) else { return problem = "No browser opened. Nothing was sent." }
        copyFiles()
        handOver(to: .gitHub)
    }

    /// One Command V in the browser then uploads all of them.
    func copyFiles() {
        let files = files
        guard !files.isEmpty else { return }
        Clipboard.write(to: world.pasteboard(), isOwn: true) { _ = $0.writeObjects(files as [NSURL]) }
    }

    func showFiles() { NSWorkspace.shared.activateFileViewerSelecting(files) }

    func writeEmail() {
        guard canSend, offersEmail else { return }
        problem = nil
        let text = ([draft.text] + sentDetails).joined(separator: "\n"), files = attachments.filter { $0.state == .ready }.compactMap(\.name).map(store.url)
        guard world.email(world.emailAddress, "jpy: " + FeedbackIssue.title(draft.text), text, files) else { return problem = "No mail app is set up on this Mac." }
        handOver(to: .email)
    }

    private func handOver(to channel: FeedbackDraft.Channel) {
        (draft.handedTo, canFinish) = (channel, false)
        save()
        Task {
            try? await Task.sleep(for: .seconds(1))
            canFinish = true
        }
    }

    func keepEditing() {
        draft.handedTo = nil
        saveSoon()
    }

    /// The person says it is sent, so nothing of it stays here.
    func finish() {
        saving?.cancel()
        work.values.forEach { $0.cancel() }
        (attachments, draft, problem, saveProblem) = ([], FeedbackDraft(), nil, nil)
        store.clear()
    }
}
