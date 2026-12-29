import SwiftUI

struct MirrorView: View {
    let model: MirrorModel
    let size: ActivitySize
    @State private var hovering = false
    @Environment(\.openURL) private var openURL

    init(model: MirrorModel, size: ActivitySize) {
        self.model = model
        self.size = size
    }

    var body: some View {
        if model.phase == .live {
            Tile(padding: 0) {
                CameraPreview(session: model.session)
                    .accessibilityElement()
                    .accessibilityLabel("Camera picture")
                    .overlay(alignment: .bottom) { controls.opacity(hovering ? 1 : 0) }
            }
            .contentShape(.rect)
            .onHover { hovering = $0 }
            .animation(Theme.content, value: hovering)
        } else {
            Tile { notice }
        }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            if let feed = model.feed, feed.options.count > 1 {
                IconButton(symbol: "arrow.triangle.2.circlepath.camera.fill", label: "Switch camera", tint: Theme.primary) { model.switchCamera() }
                    .background(Theme.ink, in: .circle)
                Text(feed.active.name)
                    .font(.islandCaption)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Theme.ink, in: .capsule)
            }
            Spacer(minLength: 0)
            IconButton(symbol: "stop.fill", label: "Stop camera", tint: Theme.primary) { model.turnOff() }
                .background(Theme.ink, in: .circle)
        }
        .padding(10)
    }

    private var notice: Notice {
        switch model.phase {
        case .off, .live:
            Notice(symbol: "web.camera.fill", title: "Mirror", message: "The camera stays off until you start it.",
                   actionTitle: "Start", action: model.turnOn)
        case .starting:
            Notice(symbol: "web.camera.fill", title: "Starting the camera", actionTitle: "Cancel", action: model.turnOff)
        case .interrupted:
            Notice(symbol: "pause.fill", title: "Camera paused", message: "The picture returns when the camera is free.",
                   actionTitle: "Stop", action: model.turnOff)
        case .denied:
            Notice(symbol: "lock.fill", title: "Camera access is off", message: "Allow jpy under Camera in Privacy settings.",
                   actionTitle: "Open settings", action: openPrivacySettings)
        case .restricted:
            Notice(symbol: "lock.fill", title: "Camera is restricted", message: "A rule on this Mac blocks camera access.",
                   actionTitle: "Open settings", action: openPrivacySettings)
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
