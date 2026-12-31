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
            Picker(selection: options.shape) {
                Text("Whole picture").tag(MirrorOptions.Shape.whole)
                Text("Fill the tile").tag(MirrorOptions.Shape.tile)
                Text("Circle").tag(MirrorOptions.Shape.circle)
            } label: {
                Text("Shape")
                Text("Filling the tile cuts off the top and bottom.")
            }
            Toggle(isOn: options.isFlipped) {
                Text("Flip the picture")
                Text("Like a real mirror. Others on a call see the opposite.")
            }
            Picker("Put photos", selection: options.photos) {
                Text("On the shelf").tag(MirrorOptions.Photos.shelf)
                Text("On the clipboard").tag(MirrorOptions.Photos.clipboard)
            }
        } footer: { SectionNote("Most of these also appear when you point at the picture. Pinch to zoom.") }
        .onAppear { model.findCameras() }
        MoreSettings {
            Section {
                LabeledContent("Zoom") {
                    HStack {
                        Slider(value: options.zoom, in: MirrorOptions.zoomRange)
                        Text(options.zoom.wrappedValue.formatted(.number.precision(.fractionLength(1))) + "x").monospacedDigit().frame(width: 34, alignment: .trailing)
                    }
                }
                Toggle(isOn: options.hasLight) {
                    Text("Light around the picture")
                    Text("For dark rooms.")
                }
            }
        }
    }
}
