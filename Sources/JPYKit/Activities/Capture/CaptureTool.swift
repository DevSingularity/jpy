import AppKit

enum CaptureOutcome: Equatable {
    case taken(URL)
    /// Escape, or a click that selected nothing.
    case cancelled
    case failed
}

/// Takes the picture. Replaced in tests, so they never see the real screen.
protocol CaptureTaking {
    func take(_ action: CaptureAction, options: CaptureOptions) async -> CaptureOutcome
}

/// macOS's own capture tool. It brings the selection everyone knows, and jpy never sees more than was selected.
struct SystemCaptureTool: CaptureTaking {
    func take(_ action: CaptureAction, options: CaptureOptions) async -> CaptureOutcome {
        let format = action.isPicture ? options.format : .png
        let file = FileManager.default.temporaryDirectory.appending(path: "jpy-\(UUID().uuidString).\(format.fileExtension)")
        let display = await MainActor.run { Self.displayUnderPointer() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = Self.arguments(for: action, options: options, display: display) + [file.path]
        let errors = Pipe()
        process.standardError = errors
        let hasStarted = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            process.terminationHandler = { _ in continuation.resume(returning: true) }
            do { try process.run() } catch {
                process.terminationHandler = nil
                continuation.resume(returning: false)
            }
        }
        guard hasStarted else { return .failed }
        if FileManager.default.fileExists(atPath: file.path) { return .taken(file) }
        // Cancelling leaves no file and says nothing.
        return errors.fileHandleForReading.availableData.isEmpty ? .cancelled : .failed
    }

    static func arguments(for action: CaptureAction, options: CaptureOptions, display: CGRect) -> [String] {
        let format = action.isPicture ? options.format : .png
        let common = (options.hasSound ? [] : ["-x"]) + ["-t", format.fileExtension]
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

/// Screen Recording permission, replaceable in tests.
struct CaptureAccess {
    /// Never asks.
    var isGranted: () -> Bool
    /// macOS shows its question once. Later calls do nothing.
    var ask: () -> Void

    static let system = CaptureAccess(isGranted: { CGPreflightScreenCaptureAccess() }, ask: { CGRequestScreenCaptureAccess() })
    static let settingsPage = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
}
