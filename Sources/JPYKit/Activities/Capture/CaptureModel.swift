import AppKit
import Observation

@MainActor @Observable
final class CaptureModel: ActivityModel {
    enum Phase: Equatable {
        case idle, waiting(Int), selecting, reading
    }

    enum Problem: Equatable {
        case noText, noCode, noPicture, notTaken, notSaved

        var message: String {
            switch self {
            case .noText: "No text there"
            case .noCode: "No code there"
            case .noPicture: "No picture on the clipboard"
            case .notTaken: "Could not capture"
            case .notSaved: "Could not save it"
            }
        }
    }

    let preferences: Preferences
    private(set) var phase = Phase.idle
    /// The last thing that was read, until it is dismissed or a picture is taken.
    private(set) var reading: CaptureReading?
    private(set) var problem: Problem?
    /// Someone tried to capture and macOS does not allow it.
    private(set) var needsPermission = false
    private(set) var stored: [CapturePicture] = []
    /// Shortcuts another app holds.
    var unavailableShortcuts: Set<CaptureAction> = []

    /// Closes the panel, so it is not in the picture.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// Shows a few words beside the camera for some seconds.
    @ObservationIgnored var announce: (HUDEvent, Double) -> Void = { _, _ in }
    @ObservationIgnored var pauseShortcuts: (Bool) -> Void = { _ in }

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
        if case .waiting = phase { cancel(); return true }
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
    func loadDemo(reading: CaptureReading?, needsPermission: Bool = false, problem: Problem? = nil, phase: Phase = .idle, isEmpty: Bool = false) {
        loadDemo()
        (self.reading, self.needsPermission, self.problem, self.phase) = (reading, needsPermission, problem, phase)
        if isEmpty { stored = [] }
    }

    // MARK: Capturing

    /// Returns false when macOS has to allow it first, so the caller can show the tile that explains it.
    @discardableResult
    func perform(_ action: CaptureAction) -> Bool {
        guard !isDemo else { return true }
        // Asking for another one during the countdown calls it off.
        if case .waiting = phase { cancel(); return true }
        guard phase == .idle else { return true }
        needsPermission = false
        if !access.isGranted() {
            access.ask()
            needsPermission = !access.isGranted()
            guard !needsPermission else { return false }
        }
        problem = nil
        closePanel()
        let options = options
        run { await $0.capture(action, options) }
        return true
    }

    func cancel() {
        work?.cancel()
        work = nil
        phase = .idle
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
        let outcome = await tool.take(action, options: options)
        guard !Task.isCancelled else {
            if case .taken(let file) = outcome { try? FileManager.default.removeItem(at: file) }
            return
        }
        switch outcome {
        case .cancelled: break
        case .failed: fail(.notTaken)
        case .taken(let file):
            if action.isPicture { keep(file, options) } else { await read(file, as: action == .code ? .code : .text, isTemporary: true) }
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

    private func read(_ file: URL, as mode: CaptureReader.Mode, isTemporary: Bool) async {
        phase = .reading
        let result = await CaptureReader.read(file, as: mode, joinsLines: options.joinsLines)
        if isTemporary { try? FileManager.default.removeItem(at: file) }
        guard !Task.isCancelled else { return }
        guard let result else { return fail(mode == .code ? .noCode : .noText) }
        reading = result
        copy(result)
        say(Self.firstWords(result.text), symbol: result.kind == .code ? "qrcode" : "text.viewfinder", for: 3)
    }

    /// Text from a picture taken earlier.
    func readText(in picture: CapturePicture) {
        guard !isDemo, phase == .idle else { return }
        problem = nil
        run { await $0.read(picture.url, as: .text, isTemporary: false) }
    }

    /// Works without any permission, because macOS made the picture.
    func readClipboard() {
        guard !isDemo, phase == .idle else { return }
        problem = nil
        guard let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff) else { return fail(.noPicture) }
        let file = FileManager.default.temporaryDirectory.appending(path: "jpy-\(UUID().uuidString)")
        guard (try? data.write(to: file)) != nil else { return fail(.noPicture) }
        run { await $0.read(file, as: .text, isTemporary: true) }
    }

    func copy(_ reading: CaptureReading) {
        guard !isDemo else { return }
        Clipboard.write(to: pasteboard) { $0.setString(reading.text, forType: .string) }
    }

    func dismissReading() { reading = nil }
    func dismissProblem() { problem = nil }

    // MARK: Pictures

    private func keep(_ file: URL, _ options: CaptureOptions) {
        defer { try? FileManager.default.removeItem(at: file) }
        guard let data = try? Data(contentsOf: file) else { return fail(.notTaken) }
        let now = Date()
        reading = nil
        do {
            if options.kept > 0 {
                try store.add(data, format: options.format, at: now)
                store.prune(to: options.kept)
                stored = store.load()
            }
            switch options.destination {
            case .clipboard: copy(data)
            case .shelf: ShelfInbox.send(data, named: "\(CaptureStore.name(at: now)).\(options.format.fileExtension)", through: inbox)
            case .folder: try CaptureStore.write(data, into: options.folderURL, format: options.format, at: now)
            }
        } catch { return fail(.notSaved) }
        say(options.destination.confirmation, symbol: "photo", for: 2)
    }

    /// As a PNG, which every app can paste.
    private func copy(_ data: Data) {
        guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return }
        Clipboard.write(to: pasteboard) { $0.setData(png, forType: .png) }
    }

    func copy(_ picture: CapturePicture) {
        guard !isDemo, let data = try? Data(contentsOf: picture.url) else { return }
        copy(data)
    }

    func sendToShelf(_ picture: CapturePicture) {
        guard !isDemo, let data = try? Data(contentsOf: picture.url) else { return }
        ShelfInbox.send(data, named: picture.url.lastPathComponent, through: inbox)
    }

    func remove(_ picture: CapturePicture) {
        guard !isDemo else { return }
        store.remove(picture)
        stored = store.load()
    }

    func removeAll() {
        guard !isDemo else { return }
        stored.forEach(store.remove)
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
