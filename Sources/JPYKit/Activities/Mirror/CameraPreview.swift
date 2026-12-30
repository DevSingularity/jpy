import AVFoundation
import SwiftUI

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let isFlipped: Bool
    let zoom: Double
    let onPinch: (_ amount: Double, _ isOver: Bool) -> Void

    func makeNSView(context: Context) -> PreviewView { PreviewView(session: session) }

    func updateNSView(_ view: PreviewView, context: Context) {
        view.onPinch = onPinch
        view.show(isFlipped: isFlipped, zoom: zoom)
    }

    static func dismantleNSView(_ view: PreviewView, coordinator: ()) { view.preview.session = nil }

    final class PreviewView: NSView {
        let preview: AVCaptureVideoPreviewLayer
        var onPinch: (Double, Bool) -> Void = { _, _ in }
        private var zoom = 1.0

        init(session: AVCaptureSession) {
            preview = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            preview.videoGravity = .resizeAspectFill
            wantsLayer = true
            layer?.masksToBounds = true
            layer?.addSublayer(preview)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        func show(isFlipped: Bool, zoom: Double) {
            if let connection = preview.connection, connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                if connection.isVideoMirrored != isFlipped { connection.isVideoMirrored = isFlipped }
            }
            self.zoom = zoom
            needsLayout = true
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds.insetBy(dx: -bounds.width * (zoom - 1) / 2, dy: -bounds.height * (zoom - 1) / 2)
            CATransaction.commit()
        }

        override func magnify(with event: NSEvent) {
            onPinch(event.magnification, event.phase == .ended || event.phase == .cancelled)
        }
    }
}
