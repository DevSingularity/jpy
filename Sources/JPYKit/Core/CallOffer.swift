import AVFoundation

extension Services {
    /// A look in the mirror in the last minutes before a call. Gives way to Join a minute before it starts.
    var mirrorOffer: ClosedOffer? {
        let values = preferences.values
        guard values.calendarOptions.offersMirror, values.inUse.contains(.mirror), state.hasFreeCamera, calendar.comingCall != nil else { return nil }
        return ClosedOffer(title: "Mirror", label: "Look in the mirror before the call", tint: Theme.primary, width: 58) { [weak self] in self?.reveal(.mirror) }
    }

    /// Asked when a call comes near, away from the main thread, because the first answer can take a while.
    func lookForCamera() {
        Task {
            let found = await Task.detached(priority: .utility) { CameraCheck.isFree() }.value
            if state.hasFreeCamera != found { state.hasFreeCamera = found }
        }
    }
}

/// Turns nothing on and asks for nothing.
enum CameraCheck {
    /// False without a camera, when jpy was refused, and while another app uses it, as during a call.
    static func isFree() -> Bool {
        guard ![.denied, .restricted].contains(AVCaptureDevice.authorizationStatus(for: .video)) else { return false }
        let cameras = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .continuityCamera, .external], mediaType: .video, position: .unspecified).devices
        return cameras.contains { !$0.isSuspended } && !cameras.contains(where: \.isInUseByAnotherApplication)
    }
}
