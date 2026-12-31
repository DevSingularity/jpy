import AppKit
import Observation

@MainActor @Observable
final class CaptureModel: ActivityModel {
    enum Phase: Equatable {
        case idle, waiting(Int), selecting, reading
    }

    enum Problem: Equatable {
        case noText, noCode, noPicture, notTaken, notRead, notKept, notSaved

        var message: String {
            switch self {
            case .noText: "No text there"
            case .noCode: "No code there"
            case .noPicture: "No picture on the clipboard"
            case .notTaken: "Could not take the picture"
            case .notRead: "Could not read it"
            case .notKept: "Could not keep it on the tile"
            case .notSaved: "Could not save to the folder"
            }
        }

        /// Where the picture went instead.
        var detail: String? { self == .notSaved ? "The picture is on your clipboard." : nil }
    }

    let preferences: Preferences
    private(set) var phase = Phase.idle
    /// The last thing that was read, until it is dismissed or a picture is taken.
    private(set) var reading: CaptureReading? { didSet { (tablePicture, table) = (nil, nil) } }
    /// Set when that looks like a table, to read it as one when somebody asks. In memory only.
    private(set) var tablePicture: Data?
    private(set) var table: Table?

    enum Table: Equatable { case loading, copied(rows: Int, columns: Int, holdsFormulas: Bool), nothing, failed }

    private(set) var problem: Problem?
    /// What to do again when that failed. nil for a picture taken earlier.
    private(set) var last: CaptureAction?
    /// Someone tried to capture and macOS does not allow it.
    private(set) var needsPermission = false
    private(set) var stored: [CapturePicture] = []
    /// Shortcuts another app holds.
    var unavailableShortcuts: Set<CaptureAction> = []

    /// Closes the panel, so it is not in the picture.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// Shows a few words beside the camera for some seconds.
    @ObservationIgnored var announce: (HUDEvent, Double) -> Void = { _, _ in }
    /// Brings the tile on screen, for what is too much for the space beside the camera.
    @ObservationIgnored var reveal: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }

    /// Replaceable in tests.
    @ObservationIgnored var readTable: (URL) async -> TableReader.Answer = { await TableReader.read($0, helper: ClipboardImageReader.helper) }

    @ObservationIgnored private let tool: any CaptureTaking
    @ObservationIgnored private let access: CaptureAccess
    @ObservationIgnored private let store: CaptureStore
    @ObservationIgnored private let given: NSPasteboard?
    @ObservationIgnored private lazy var pasteboard = given ?? Clipboard.general
    @ObservationIgnored private let inbox: NotificationCenter
    @ObservationIgnored private let pause: (Duration) async throws -> Void
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored let thumbnails = CaptureThumbnails()

    init(preferences: Preferences? = nil, tool: any CaptureTaking = SystemCaptureTool(), access: CaptureAccess = .system, store: CaptureStore = .standard,
         pasteboard: NSPasteboard? = nil, inbox: NotificationCenter = .default, pause: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        (self.tool, self.access, self.store, given, self.inbox, self.pause) = (tool, access, store, pasteboard, inbox, pause)
    }

    var compact: CompactItem? { nil }
    var options: CaptureOptions { preferences.values.captureOptions }
    var pictures: [CapturePicture] { Array(stored.prefix(options.kept)) }

    func start() { if !isDemo { stored = store.load() } }

    /// A capture closes the panel, which stops a component that was only visiting. The capture goes on.
    func stop() {}

    func setVisible(_ visible: Bool) {
        guard visible, !isDemo else { return }
        stored = store.load()
        if access.isGranted() { needsPermission = false }
    }

    func escape() -> Bool {
        if callOff() { return true }
        guard needsPermission || problem != nil else { return false }
        (needsPermission, problem) = (false, nil)
        return true
    }

    func loadDemo() {
        isDemo = true
        reading = CaptureDemo.reading
        stored = CaptureDemo.pictures
        CaptureDemo.images.forEach { thumbnails.keep($1, for: $0) }
    }

    /// Fixed states for rendering.
    func loadDemo(reading: CaptureReading?, table: Table? = nil, needsPermission: Bool = false, problem: Problem? = nil, last: CaptureAction? = nil, phase: Phase = .idle, isEmpty: Bool = false) {
        loadDemo()
        (self.reading, self.needsPermission, self.problem, self.last, self.phase) = (reading, needsPermission, problem, last, phase)
        if reading?.looksLikeTable == true { (tablePicture, self.table) = (Data(), table) }
        if isEmpty { stored = [] }
    }

    // MARK: Capturing

    /// Returns false when macOS has to allow it first, so the caller can show the tile that explains it.
    @discardableResult
    func perform(_ action: CaptureAction) -> Bool {
        guard !isDemo else { return true }
        // Asking for another one calls off the one that waits.
        guard !callOff(), phase == .idle else { return true }
        needsPermission = false
        if !access.isGranted() {
            access.ask()
            needsPermission = !access.isGranted()
            guard !needsPermission else { return false }
        }
        (problem, last) = (nil, action)
        closePanel()
        let options = options
        run { await $0.capture(action, options) }
        return true
    }

    /// Ends a countdown or a selection. What was selected is still read.
    @discardableResult
    func callOff() -> Bool {
        switch phase {
        case .idle, .reading: return false
        case .waiting, .selecting:
            work?.cancel()
            (work, phase) = (nil, .idle)
            return true
        }
    }

    /// Waits for what is running.
    func settle() async { await work?.value }

    private func run(_ body: @escaping (CaptureModel) async -> Void) {
        work = Task { [weak self] in
            guard let self else { return }
            await body(self)
            if !Task.isCancelled { self.phase = .idle }
        }
    }

    private func capture(_ action: CaptureAction, _ options: CaptureOptions) async {
        do {
            if action.isPicture, options.delay > 0 { try await countDown(from: options.delay) }
            // The island leaves the screen in this phase, and needs a moment to be gone.
            phase = .selecting
            if action == .screen { try await pause(.seconds(Theme.settle)) }
        } catch { return }
        guard let draft = try? store.draft(action.format(options)) else { return fail(.notTaken) }
        defer { store.removeDraft(draft) }
        let outcome = await tool.take(action, options: options, to: draft)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .cancelled: break
        case .failed where !access.isGranted():
            // Taken back while jpy runs.
            needsPermission = true
            reveal()
        case .failed: fail(.notTaken)
        case .taken:
            // Out of the picture no longer, while it is saved.
            phase = .reading
            if action.isPicture { await keep(draft, options) } else { await read(draft, as: action == .code ? .code : .text) }
        }
    }

    private func countDown(from seconds: Int) async throws {
        for left in stride(from: seconds, to: 0, by: -1) {
            phase = .waiting(left)
            say("\(left)", symbol: "timer", for: 1)
            try await pause(.seconds(1))
        }
        // Lets the last number go.
        try await pause(.milliseconds(400))
    }

    // MARK: Reading

    private func read(_ file: URL, as mode: CaptureReader.Mode) async {
        phase = .reading
        switch await CaptureReader.read(file, as: mode, joinsLines: options.joinsLines, helper: ClipboardImageReader.helper) {
        case .failed: fail(.notRead)
        case .nothing: fail(mode == .code ? .noCode : .noText)
        case .found(let result):
            reading = result
            if result.looksLikeTable, TableReader.isOffered { tablePicture = try? Data(contentsOf: file) }
            // Nobody can see what a code says before it is read, so it is shown and not copied.
            if result.kind == .code { reveal() } else { copy(result) }
            say(Self.firstWords(result.text), symbol: result.kind == .code ? "qrcode" : "text.viewfinder", for: 3)
        }
    }

    /// Text from a picture taken earlier.
    func readText(in picture: CapturePicture) {
        guard !isDemo, phase == .idle else { return }
        (problem, last) = (nil, nil)
        run { await $0.read(picture.url, as: .text) }
    }

    /// Works without any permission, because macOS made the picture.
    func readClipboard() {
        guard !isDemo, phase == .idle else { return }
        (problem, last) = (nil, nil)
        guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return fail(.noPicture) }
        guard let draft = try? store.draft(.png), (try? data.write(to: draft)) != nil else { return fail(.notRead) }
        run {
            await $0.read(draft, as: .text)
            $0.store.removeDraft(draft)
        }
    }

    func copy(_ reading: CaptureReading) {
        guard !isDemo else { return }
        Clipboard.write(to: pasteboard) { $0.setString(reading.text, forType: .string) }
    }

    /// Takes the place of the plain text on the clipboard, for spreadsheets and documents.
    func copyTable() {
        guard !isDemo, phase == .idle, table != .loading, let tablePicture, let shown = reading else { return }
        table = .loading
        Task {
            var answer = TableReader.Answer.failed
            if let draft = try? store.draft(.png), (try? tablePicture.write(to: draft)) != nil {
                answer = await readTable(draft)
                store.removeDraft(draft)
            }
            // Something else was read meanwhile.
            guard reading == shown, table == .loading else { return }
            switch answer {
            case .found(let found):
                Clipboard.write(to: pasteboard) { found.write(to: $0) }
                table = .copied(rows: found.rows.count, columns: found.rows[0].count, holdsFormulas: found.holdsFormulas)
            case .nothing: table = .nothing
            case .failed: table = .failed
            }
        }
    }

    func dismissReading() { reading = nil }
    func dismissProblem() { problem = nil }

    func tryAgain() {
        problem = nil
        last.map { _ = perform($0) }
    }

    // MARK: Pictures

    private func keep(_ file: URL, _ options: CaptureOptions) async {
        // Large displays make pictures of many megabytes.
        guard let (data, png) = await Task.detached(operation: { (try? Data(contentsOf: file)).map { ($0, Self.png($0)) } }).value else { return fail(.notTaken) }
        let now = Date()
        reading = nil
        // The picture goes where it was asked to, even when the tile cannot keep it.
        let isKept = options.kept == 0 || (try? store.add(data, format: options.format, at: now)) != nil
        prune()
        switch options.destination {
        case .clipboard: copy(png)
        case .shelf: ShelfInbox.send(data, named: "\(CaptureStore.name(at: now)).\(options.format.fileExtension)", through: inbox)
        case .folder:
            guard (try? CaptureStore.write(data, into: options.folderURL, format: options.format, at: now)) != nil else {
                copy(png)
                return fail(.notSaved)
            }
        }
        isKept ? say(options.destination.confirmation, symbol: "photo", for: 2) : fail(.notKept)
    }

    /// Which every app can paste.
    nonisolated private static func png(_ data: Data) -> Data? {
        data.starts(with: [0x89, 0x50, 0x4E, 0x47]) ? data : NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
    }

    private func copy(_ png: Data?) {
        guard let png else { return }
        Clipboard.write(to: pasteboard) { $0.setData(png, forType: .png) }
    }

    /// False when the picture is gone, such as after somebody deleted it in Finder.
    @discardableResult
    func copy(_ picture: CapturePicture) -> Bool {
        guard let data = contents(of: picture) else { return false }
        copy(Self.png(data))
        return true
    }

    func sendToShelf(_ picture: CapturePicture) {
        guard let data = contents(of: picture) else { return }
        ShelfInbox.send(data, named: picture.url.lastPathComponent, through: inbox)
    }

    private func contents(of picture: CapturePicture) -> Data? {
        guard !isDemo else { return nil }
        let data = try? Data(contentsOf: picture.url)
        if data == nil { stored = store.load() }
        return data
    }

    /// How many pictures a smaller limit would delete.
    func excess(over limit: Int) -> Int { max(0, stored.count - limit) }

    /// Down to what the options say.
    func prune() {
        guard !isDemo else { return }
        store.prune(to: options.kept)
        stored = store.load()
    }

    func remove(_ picture: CapturePicture) {
        guard !isDemo else { return }
        store.remove(picture)
        stored = store.load()
    }

    func removeAll() {
        guard !isDemo else { return }
        store.prune(to: 0)
        stored = store.load()
    }

    // MARK: Telling

    private func fail(_ problem: Problem) {
        self.problem = problem
        say(problem.message, symbol: "exclamationmark.circle", for: 3)
    }

    /// `.limit` is the kind that shows even with volume and brightness turned off.
    private func say(_ text: String, symbol: String, for seconds: Double) {
        announce(HUDEvent(kind: .limit, symbol: symbol, tint: ActivityID.capture.tint, text: text), seconds)
    }

    /// Short enough for the space beside the camera, cut between words where possible.
    nonisolated static func firstWords(_ text: String, limit: Int = 20) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > limit else { return line }
        let cut = line.prefix(limit)
        let end = line[cut.endIndex] == " " ? cut : cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return "\(end)…"
    }
}

extension CaptureOptions.Destination {
    var title: String {
        switch self {
        case .clipboard: "Clipboard"
        case .shelf: "Shelf"
        case .folder: "A folder"
        }
    }

    var confirmation: String {
        switch self {
        case .clipboard: "Copied"
        case .shelf: "On the shelf"
        case .folder: "Saved"
        }
    }
}
