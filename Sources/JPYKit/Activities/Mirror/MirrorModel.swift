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
    let preferences: Preferences
    enum Phase: Equatable {
        case off, starting, live, interrupted, denied, restricted
        case problem(CameraProblem)
    }

    private(set) var phase = Phase.off
    private(set) var feed: CameraFeed?

    @ObservationIgnored private let camera: any MirrorCamera
    @ObservationIgnored private let access: CameraAccess
    @ObservationIgnored /// The half and full views overlap for a moment when one replaces the other.
    @ObservationIgnored private var visibleViews = 0
    @ObservationIgnored private var preferred: String?
    /// Changes on every start and stop, so late answers from an earlier start are ignored.
    @ObservationIgnored private var attempt = 0

    init(camera: (any MirrorCamera)? = nil, access: CameraAccess = .system, preferences: Preferences? = nil) {
        self.preferences = preferences ?? Preferences(defaults: nil)
        self.camera = camera ?? CaptureCamera()
        self.access = access
        self.camera.onEvent = { [weak self] in self?.handle($0) }
    }

    var compact: CompactItem? { nil }
    var session: AVCaptureSession { camera.session }

    func start() {}

    func setVisible(_ visible: Bool) {
        visibleViews = max(0, visibleViews + (visible ? 1 : -1))
        if visibleViews == 0 { turnOff() }
    }

    func loadDemo() {}

    /// The only place that may ask for camera access.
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
    }

    func switchCamera() {
        guard phase == .live, let feed, let index = feed.options.firstIndex(of: feed.active) else { return }
        preferred = feed.options[(index + 1) % feed.options.count].id
        attempt += 1
        run()
    }

    private func run() {
        phase = .starting
        let current = attempt
        camera.start(preferred: preferred) { [weak self] result in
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
