import SwiftUI

/// The picture in its shape, with the light around it when that is on.
struct MirrorFrame<Picture: View, Controls: View>: View {
    let options: MirrorOptions
    let showsControls: Bool
    @ViewBuilder let picture: Picture
    @ViewBuilder let controls: Controls

    static var lightWidth: CGFloat { 14 }

    var body: some View {
        ZStack {
            if options.hasLight { Rectangle().fill(Theme.primary) }
            switch options.shape {
            case .tile:
                picture
                    .clipShape(.rect(cornerRadius: options.hasLight ? Theme.tileRadius - Self.lightWidth + 4 : 0, style: .continuous))
                    .padding(options.hasLight ? Self.lightWidth : 0)
            case .whole:
                picture.aspectRatio(MirrorOptions.callAspect, contentMode: .fit).clipShape(.rect(cornerRadius: 12, style: .continuous))
                    .padding(options.hasLight ? Self.lightWidth : 6)
            case .circle:
                picture.aspectRatio(1, contentMode: .fit).clipShape(.circle).padding(options.hasLight ? Self.lightWidth : 10)
            }
            controls
                .padding(options.shape != .circle && options.hasLight ? Self.lightWidth + 6 : 10)
                .opacity(showsControls ? 1 : 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Along the bottom of a full picture, or on both sides of a round one.
struct MirrorControls: View {
    let model: MirrorModel
    let size: ActivitySize

    private var options: MirrorOptions { model.options }
    /// Beside the picture when the tile has room there, so nothing covers it.
    private var sideWidth: CGFloat? {
        switch options.shape {
        case .tile: nil
        case .whole: size == .full ? Theme.halfWidth + 70 : nil
        case .circle: Theme.halfWidth
        }
    }

    var body: some View {
        if let sideWidth {
            HStack(spacing: 0) {
                VStack(spacing: 6) { look }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 6) { action }
            }
            .frame(maxWidth: sideWidth)
            .overlay(alignment: .bottom) { feedback }
        } else {
            HStack(spacing: 6) {
                look
                Spacer(minLength: 0)
                action
            }
            .overlay(alignment: .top) { if size == .half { feedback.offset(y: -34) } }
            .overlay { if size == .full { feedback } }
            // The whole picture leaves a strip on each side.
            .padding(.horizontal, options.shape == .whole ? (options.hasLight ? 22 : 18) : 0)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    @ViewBuilder
    private var look: some View {
        if let feed = model.feed, feed.options.count > 1 {
            button("arrow.triangle.2.circlepath.camera.fill", "Switch camera, now \(feed.active.name)", action: model.switchCamera)
        }
        button("arrow.left.and.right.righttriangle.left.righttriangle.right.fill", options.isFlipped ? "Show it as others see you" : "Show it like a mirror",
               isOn: !options.isFlipped, action: model.flip)
        button("sun.max.fill", options.hasLight ? "Turn the light off" : "Light up the edge", isOn: options.hasLight, action: model.toggleLight)
    }

    @ViewBuilder
    private var action: some View {
        MirrorZoomButton(zoom: model.zoom, action: model.stepZoom)
        button("camera.fill", options.photos == .shelf ? "Take a photo for the shelf" : "Take a photo to the clipboard", action: model.takePhoto)
            .disabled(model.photo == .taking)
        button("stop.fill", "Stop camera", action: model.turnOff)
    }

    private func button(_ symbol: String, _ label: String, isOn: Bool = false, action: @escaping () -> Void) -> some View {
        IconButton(symbol: symbol, label: label, tint: Theme.primary, isSelected: isOn, action: action)
            .background(Theme.ink, in: .circle)
    }

    @ViewBuilder
    private var feedback: some View {
        if let text = model.photo.text {
            Text(text)
                .font(.islandCaption)
                .foregroundStyle(model.photo == .failed ? Theme.red : Theme.primary)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Theme.ink, in: .capsule)
        }
    }
}

private struct MirrorZoomButton: View {
    let zoom: Double
    let action: () -> Void
    @State private var hovering = false

    private var text: String { zoom.formatted(.number.precision(.fractionLength(0...1))) + "x" }

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.islandCaption)
                .foregroundStyle(Theme.primary)
                .frame(width: 38, height: 28)
                .background(hovering ? Theme.raisedHover : .clear, in: .capsule)
                .background(Theme.ink, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Zoom. Pinching works too.")
        .accessibilityLabel("Zoom, now \(text)")
    }
}

extension MirrorModel.PhotoState {
    var text: String? {
        switch self {
        case .idle, .taking: nil
        case .saved(.shelf): "On the shelf"
        case .saved(.clipboard): "Copied"
        case .failed: "No photo taken"
        }
    }
}
