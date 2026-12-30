import SwiftUI

struct MirrorView: View {
    let model: MirrorModel
    let size: ActivitySize
    @State private var hovering = false
    @FocusState private var hasFocus: Bool
    @Environment(\.openURL) private var openURL

    init(model: MirrorModel, size: ActivitySize) {
        self.model = model
        self.size = size
    }

    /// Feedback has to be seen even after the pointer moved on.
    private var showsControls: Bool { hovering || hasFocus || model.photo != .idle }

    var body: some View {
        if model.phase == .live {
            Tile(padding: 0) {
                MirrorFrame(options: model.options, showsControls: showsControls) {
                    CameraPreview(session: model.session, isFlipped: model.options.isFlipped, zoom: model.zoom) { model.pinched(by: $0, isOver: $1) }
                        .accessibilityElement()
                        .accessibilityLabel("Camera picture")
                } controls: {
                    MirrorControls(model: model, size: size).focused($hasFocus)
                }
            }
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .animation(Theme.content, value: showsControls)
        } else if model.phase == .off {
            MirrorIdle(options: model.options, start: model.turnOn)
        } else {
            Tile { notice }
        }
    }

    private var notice: Notice {
        switch model.phase {
        case .off, .live, .starting:
            Notice(symbol: "web.camera.fill", title: "Starting the camera", actionTitle: "Cancel", action: model.turnOff)
        case .interrupted:
            Notice(symbol: "pause.fill", title: "Camera paused", message: "The picture returns when the camera is free.",
                   actionTitle: "Stop", action: model.turnOff)
        case .denied:
            Notice(symbol: "lock.fill", title: "Camera access is off", message: "Allow jpy under Camera in System Settings.",
                   actionTitle: "Open System Settings", action: openPrivacySettings)
        case .restricted:
            Notice(symbol: "lock.fill", title: "Camera access is restricted", message: "A rule on this Mac blocks it.",
                   actionTitle: "Open System Settings", action: openPrivacySettings)
        case .problem(let problem):
            Notice(symbol: "video.slash.fill", title: problem.title, message: problem.message,
                   actionTitle: "Try again", action: model.turnOn)
        }
    }

    private func openPrivacySettings() {
        openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
    }
}

private extension CameraProblem {
    var title: String {
        switch self {
        case .noCamera: "No camera found"
        case .busy: "Camera is in use"
        case .disconnected: "Camera disconnected"
        case .failed: "The camera did not start"
        }
    }

    var message: String {
        switch self {
        case .noCamera: "Connect a camera, then try again."
        case .busy: "Close the app that is using it."
        case .disconnected: "Reconnect it, or use another camera."
        case .failed: "Another app may be using it."
        }
    }
}
