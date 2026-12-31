import AppKit

enum CaptureOutcome: Equatable {
    case taken
    /// Escape, a click that selected nothing, or nobody there to select.
    case cancelled
    case failed
}

/// Takes the picture. Replaced in tests, so they never see the real screen.
protocol CaptureTaking {
    func take(_ action: CaptureAction, options: CaptureOptions, to file: URL) async -> CaptureOutcome
}

/// macOS's own capture tool. It brings the selection everyone knows, and jpy never sees more than was selected.
struct SystemCaptureTool: CaptureTaking {
    var program = URL(fileURLWithPath: "/usr/sbin/screencapture")
    /// The notch is out of sight until the tool ends, so it may not wait for ever.
    var limit: (CaptureAction) -> DispatchTimeInterval = { $0 == .screen ? .seconds(10) : .seconds(120) }

    /// Cancelling the task ends the selection.
    func take(_ action: CaptureAction, options: CaptureOptions, to file: URL) async -> CaptureOutcome {
        let display = await MainActor.run { Self.displayUnderPointer() }
        let process = Process(), errors = Pipe()
        process.executableURL = program
        process.arguments = Self.arguments(for: action, options: options, display: display) + [file.path]
        process.standardError = errors
        let hasStarted = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                process.terminationHandler = { _ in continuation.resume(returning: true) }
                do { try process.run() } catch {
                    process.terminationHandler = nil
                    return continuation.resume(returning: false)
                }
                if Task.isCancelled { Self.end(process) }
                DispatchQueue.global().asyncAfter(deadline: .now() + limit(action)) { Self.end(process) }
            }
        } onCancel: { Self.end(process) }
        guard hasStarted else { return .failed }
        if process.terminationReason == .uncaughtSignal { return .cancelled }
        if FileManager.default.fileExists(atPath: file.path) { return .taken }
        // Cancelling leaves no file and says nothing.
        return errors.fileHandleForReading.availableData.isEmpty ? .cancelled : .failed
    }

    private static func end(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
    }

    static func arguments(for action: CaptureAction, options: CaptureOptions, display: CGRect) -> [String] {
        let common = (options.hasSound ? [] : ["-x"]) + ["-t", action.format(options).fileExtension]
        switch action {
        case .text, .code, .area: return common + ["-i"]
        case .window: return common + ["-i", "-W"]
        case .screen:
            let area = [display.minX, display.minY, display.width, display.height].map { String(Int($0)) }.joined(separator: ",")
            return common + (options.includesPointer ? ["-C"] : []) + ["-R", area]
        }
    }

    /// In the coordinates the tool uses, which start at the top left of the main display.
    @MainActor
    private static func displayUnderPointer() -> CGRect {
        let point = CGEvent(source: nil)?.location ?? .zero
        var display = CGMainDisplayID(), count: UInt32 = 0
        CGGetDisplaysWithPoint(point, 1, &display, &count)
        return CGDisplayBounds(count > 0 ? display : CGMainDisplayID())
    }
}

extension CaptureAction {
    /// Text and codes need a sharp picture, whatever pictures are saved as.
    func format(_ options: CaptureOptions) -> CaptureOptions.Format { isPicture ? options.format : .png }
}

/// Screen Recording permission, replaceable in tests.
struct CaptureAccess {
    /// Never asks.
    var isGranted: () -> Bool
    /// macOS shows its question once. Later calls do nothing.
    var ask: () -> Void

    static let system = CaptureAccess(isGranted: { CGPreflightScreenCaptureAccess() }, ask: { CGRequestScreenCaptureAccess() })
    static let settingsPage = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    /// What System Settings calls it.
    static let name = if #available(macOS 15, *) { "Screen & System Audio Recording" } else { "Screen Recording" }
}
