import AppKit
import AVFoundation
import Observation

/// Camera permission, replaceable in tests.
struct CameraAccess {
    var status: @MainActor () -> AVAuthorizationStatus
    var request: @MainActor () async -> Bool

    static let system = CameraAccess(
        status: { AVCaptureDevice.authorizationStatus(for: .video) },
        request: { await AVCaptureDevice.requestAccess(for: .video) })
}

@MainActor @Observable
final class MirrorModel: ActivityModel {
    enum Phase: Equatable {
        case off, starting, live, interrupted, denied, restricted
        case problem(CameraProblem)
    }

    enum PhotoState: Equatable {
        case idle, taking, saved(MirrorOptions.Photos), failed
    }

    let preferences: Preferences
    private(set) var phase = Phase.off
    private(set) var photo = PhotoState.idle
    /// Cameras found for the settings page.
    private(set) var cameras: [CameraOption] = []
    /// Zoom while fingers are still pinching. Saved when they let go.
    private(set) var pinch: Double?
    private(set) var feed: CameraFeed?

    @ObservationIgnored private let camera: any MirrorCamera
    @ObservationIgnored private let access: CameraAccess
    /// The half and full views overlap for a moment when one replaces the other.
    @ObservationIgnored private var visibleViews = 0
    @ObservationIgnored private let given: NSPasteboard?
    @ObservationIgnored private lazy var pasteboard = given ?? Clipboard.general
    @ObservationIgnored private let inbox: NotificationCenter
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var photoTimer: Task<Void, Never>?
    /// The camera choice that is running.
    @ObservationIgnored private var requested: String?
    /// Changes on every start and stop, so late answers from an earlier start are ignored.
    @ObservationIgnored private var attempt = 0

    init(camera: (any MirrorCamera)? = nil, access: CameraAccess = .system, preferences: Preferences? = nil,
         pasteboard: NSPasteboard? = nil, inbox: NotificationCenter = .default) {
        given = pasteboard
        self.inbox = inbox
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.camera = camera ?? CaptureCamera()
        self.access = access
        self.camera.onEvent = { [weak self] in self?.handle($0) }
        trackCamera()
    }

    var compact: CompactItem? { nil }
    var session: AVCaptureSession { camera.session }

    func start() {}

    func setVisible(_ visible: Bool) {
        visibleViews = max(0, visibleViews + (visible ? 1 : -1))
        if visibleViews == 0 { turnOff() }
    }

    func loadDemo() { isDemo = true }

    // MARK: Options

    private(set) var options: MirrorOptions {
        get { preferences.values.mirrorOptions }
        set { preferences.values.mirrorOptions = newValue }
    }

    var zoom: Double { pinch ?? options.zoom }

    func flip() { options.isFlipped.toggle() }
    func toggleLight() { options.hasLight.toggle() }
    func stepZoom() { options.zoom = MirrorOptions.nextZoom(after: options.zoom) }

    func pinched(by amount: Double, isOver: Bool) {
        let zoom = MirrorOptions.clamped(zoom * (1 + amount))
        pinch = isOver ? nil : zoom
        if isOver { options.zoom = (zoom * 10).rounded() / 10 }
    }

    func findCameras() {
        guard !isDemo else { return }
        camera.findCameras { [weak self] in self?.cameras = $0 }
    }

    /// Another choice in Settings moves a running picture to that camera.
    private func trackCamera() {
        withObservationTracking { _ = preferences.values.mirrorOptions } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.phase == .live, self.options.camera != self.requested {
                    self.attempt += 1
                    self.run()
                }
                self.trackCamera()
            }
        }
    }

    // MARK: Photos

    func takePhoto() {
        guard phase == .live, photo != .taking else { return }
        photo = .taking
        let current = attempt, options = options, zoom = zoom
        camera.takePhoto { [weak self] data in
            Task { @MainActor in
                let picture = await Task.detached(priority: .userInitiated) {
                    data.flatMap { MirrorPhoto.develop($0, zoom: zoom, isFlipped: options.isFlipped) }
                }.value
                guard let self else { return }
                // Stopped before the picture was taken: there is nothing to report. A finished one is still kept.
                if picture == nil, current != self.attempt { return self.photo = .idle }
                self.keep(picture, in: options.photos)
            }
        }
    }

    private func keep(_ picture: Data?, in place: MirrorOptions.Photos) {
        if let picture {
            switch place {
            case .shelf: ShelfInbox.send(picture, named: MirrorPhoto.fileName(at: .now), through: inbox)
            case .clipboard:
                Clipboard.write(to: pasteboard) { board in _ = NSImage(data: picture).map { board.writeObjects([$0]) } }
            }
        }
        photo = picture == nil ? .failed : .saved(place)
        photoTimer?.cancel()
        photoTimer = Task {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { photo = .idle }
        }
    }

    // MARK: Turning on and off

    /// Until somebody answered macOS, opening Mirror asks nothing. Start does.
    var asksFirst: Bool { !isDemo && access.status() == .notDetermined }

    /// Mirror was opened by name.
    func opened() {
        if !asksFirst { turnOn() }
    }

    /// The only place that may ask for camera access, by a click on Start.
    func turnOn() {
        guard visibleViews > 0, phase != .starting, phase != .live else { return }
        attempt += 1
        switch access.status() {
        case .authorized: run()
        case .denied: phase = .denied
        case .restricted: phase = .restricted
        default:
            phase = .starting
            let current = attempt
            Task {
                let isAllowed = await access.request()
                guard current == attempt else { return }
                if isAllowed { run() } else { phase = .denied }
            }
        }
    }

    func turnOff() {
        attempt += 1
        if phase != .off { camera.stop() }
        phase = .off
        feed = nil
        pinch = nil
    }

    func switchCamera() {
        guard phase == .live, let feed, let index = feed.options.firstIndex(of: feed.active) else { return }
        options.camera = feed.options[(index + 1) % feed.options.count].id
        attempt += 1
        run()
    }

    private func run() {
        phase = .starting
        let current = attempt
        requested = options.camera
        camera.start(preferred: requested) { [weak self] result in
            guard let self, current == attempt else { return }
            switch result {
            case .success(let feed):
                self.feed = feed
                phase = .live
            case .failure(let problem):
                fail(problem)
            }
        }
    }

    private func handle(_ event: CameraEvent) {
        switch event {
        case .interrupted where phase == .live: phase = .interrupted
        case .resumed where phase == .interrupted: phase = .live
        case .stopped(let problem) where [.starting, .live, .interrupted].contains(phase): fail(problem)
        default: break
        }
    }

    private func fail(_ problem: CameraProblem) {
        turnOff()
        phase = .problem(problem)
    }
}
