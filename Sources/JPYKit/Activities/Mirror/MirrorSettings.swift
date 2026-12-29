import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct MirrorSettings: View {
    let model: MirrorModel
    @Bindable var preferences: Preferences

    private var options: Binding<MirrorOptions> { $preferences.values.mirrorOptions }

    var body: some View {
        Section {
            Picker("Camera", selection: options.camera) {
                Text("Automatic").tag(String?.none)
                ForEach(model.cameras) { Text($0.name).tag(Optional($0.id)) }
                if let chosen = options.camera.wrappedValue, !model.cameras.contains(where: { $0.id == chosen }) {
                    Text("Not connected").tag(Optional(chosen))
                }
            }
            Picker("Shape", selection: options.shape) {
                Text("Fill the tile").tag(MirrorOptions.Shape.tile)
                Text("Circle").tag(MirrorOptions.Shape.circle)
            }
            Toggle(isOn: options.isFlipped) {
                Text("Flip the picture")
                Text("Like a real mirror. Off shows what others see on a call.")
            }
            LabeledContent("Zoom") {
                HStack {
                    Slider(value: options.zoom, in: MirrorOptions.zoomRange)
                    Text(options.zoom.wrappedValue.formatted(.number.precision(.fractionLength(1))) + "x").monospacedDigit().frame(width: 34, alignment: .trailing)
                }
            }
            Toggle(isOn: options.hasLight) {
                Text("Light around the picture")
                Text("A bright edge for dark rooms.")
            }
        } header: { Text("Picture") } footer: { SectionNote("Move the pointer over the picture to change most of these there. Pinch to zoom.") }
        Section("Photos") {
            Picker("Put photos", selection: options.photos) {
                Text("On the shelf").tag(MirrorOptions.Photos.shelf)
                Text("On the clipboard").tag(MirrorOptions.Photos.clipboard)
            }
        }
        .onAppear { model.findCameras() }
    }
}
