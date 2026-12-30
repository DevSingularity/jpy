@preconcurrency import AVFoundation

struct CameraOption: Equatable, Identifiable {
    var id: String
    var name: String
    var isBuiltIn: Bool

    static func builtInFirst(_ options: [CameraOption]) -> [CameraOption] {
        options.filter(\.isBuiltIn) + options.filter { !$0.isBuiltIn }
    }
}

enum CameraProblem: Error, Equatable { case noCamera, busy, disconnected, failed }

enum CameraEvent: Equatable {
    case interrupted, resumed
    case stopped(CameraProblem)
}

struct CameraFeed: Equatable {
    var active: CameraOption
    var options: [CameraOption]
}

@MainActor
protocol MirrorCamera: AnyObject {
    var session: AVCaptureSession { get }
    var onEvent: ((CameraEvent) -> Void)? { get set }
    /// Work happens in call order, so a stop after a start always wins.
    func start(preferred: String?, completion: @escaping @MainActor (Result<CameraFeed, CameraProblem>) -> Void)
    func stop()
    /// nil when no picture could be taken.
    func takePhoto(completion: @escaping @MainActor (Data?) -> Void)
    /// Looks for cameras without turning one on.
    func findCameras(completion: @escaping @MainActor ([CameraOption]) -> Void)
}

@MainActor
final class CaptureCamera: MirrorCamera {
    var onEvent: ((CameraEvent) -> Void)?
    private(set) lazy var session = AVCaptureSession()
    private let queue = DispatchQueue(label: "jpy.mirror.camera", qos: .userInitiated)
    private var observers: [any NSObjectProtocol] = []
    private lazy var photoOutput = AVCapturePhotoOutput()
    private var receiver: PhotoReceiver?

    func start(preferred: String?, completion: @escaping @MainActor (Result<CameraFeed, CameraProblem>) -> Void) {
        observe()
        let session = session, photoOutput = photoOutput
        queue.async {
            let result = Self.run(session, photoOutput, preferred: preferred)
            DispatchQueue.main.async { completion(result) }
        }
    }

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        let session = session
        queue.async { Self.shutDown(session) }
    }

    func takePhoto(completion: @escaping @MainActor (Data?) -> Void) {
        guard receiver == nil else { return }
        let receiver = PhotoReceiver { [weak self] data in
            self?.receiver = nil
            completion(data)
        }
        // The output does not keep its delegate.
        self.receiver = receiver
        let photoOutput = photoOutput
        queue.async {
            guard photoOutput.connection(with: .video)?.isActive == true else { return receiver.finish(nil) }
            photoOutput.capturePhoto(with: AVCapturePhotoSettings(), delegate: receiver)
        }
    }

    func findCameras(completion: @escaping @MainActor ([CameraOption]) -> Void) {
        queue.async {
            let options = Self.find().options
            DispatchQueue.main.async { completion(options) }
        }
    }

    private nonisolated static func find() -> (devices: [AVCaptureDevice], options: [CameraOption]) {
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external],
                                                       mediaType: .video, position: .unspecified).devices
        return (devices, CameraOption.builtInFirst(devices.map {
            CameraOption(id: $0.uniqueID, name: $0.localizedName, isBuiltIn: $0.deviceType == .builtInWideAngleCamera)
        }))
    }

    private nonisolated static func run(_ session: AVCaptureSession, _ photoOutput: AVCapturePhotoOutput, preferred: String?) -> Result<CameraFeed, CameraProblem> {
        shutDown(session)
        let (devices, options) = find()
        guard let active = options.first(where: { $0.id == preferred }) ?? options.first,
              let device = devices.first(where: { $0.uniqueID == active.id }) else { return .failure(.noCamera) }
        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { return .failure(.busy) }
            session.beginConfiguration()
            session.addInput(input)
            // Pictures are a bonus. The mirror works without them.
            if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
            session.commitConfiguration()
            session.startRunning()
            guard session.isRunning else {
                shutDown(session)
                return .failure(.failed)
            }
            return .success(CameraFeed(active: active, options: options))
        } catch {
            return .failure(problem(for: error))
        }
    }

    private nonisolated static func shutDown(_ session: AVCaptureSession) {
        if session.isRunning { session.stopRunning() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
    }

    private nonisolated static func problem(for error: (any Error)?) -> CameraProblem {
        switch (error as? AVError)?.code {
        case .deviceInUseByAnotherApplication, .deviceAlreadyUsedByAnotherSession: .busy
        case .deviceNotConnected, .deviceWasDisconnected: .disconnected
        default: .failed
        }
    }

    private func observe() {
        guard observers.isEmpty else { return }
        func on(_ name: Notification.Name, from object: AnyObject?, _ event: @escaping @MainActor (Notification) -> CameraEvent?) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    if let self, let event = event(note) { self.onEvent?(event) }
                }
            })
        }
        on(AVCaptureSession.wasInterruptedNotification, from: session) { _ in .interrupted }
        on(AVCaptureSession.interruptionEndedNotification, from: session) { _ in .resumed }
        on(AVCaptureSession.runtimeErrorNotification, from: session) {
            .stopped(Self.problem(for: $0.userInfo?[AVCaptureSessionErrorKey] as? any Error))
        }
        on(AVCaptureDevice.wasDisconnectedNotification, from: nil) { [weak self] note in
            let inputs = self?.session.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device } ?? []
            return inputs.contains { $0 === note.object as AnyObject? } ? .stopped(.disconnected) : nil
        }
    }
}

private final class PhotoReceiver: NSObject, AVCapturePhotoCaptureDelegate, Sendable {
    private let completion: @MainActor @Sendable (Data?) -> Void

    init(completion: @escaping @MainActor @Sendable (Data?) -> Void) { self.completion = completion }

    func finish(_ data: Data?) {
        DispatchQueue.main.async { [completion] in completion(data) }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: (any Error)?) {
        finish(error == nil ? photo.fileDataRepresentation() : nil)
    }
}
