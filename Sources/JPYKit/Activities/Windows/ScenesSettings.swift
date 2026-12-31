import SwiftUI

/// The scenes of Windows, with a name for the next one.
struct ScenesSettings: View {
    let model: WindowsModel
    @Environment(\.openURL) private var openURL
    @State private var renaming: WindowScene?
    @State private var newName = ""

    private var scenes: ScenesModel { model.scenes }

    var body: some View {
        @Bindable var scenes = model.scenes
        Section {
            ForEach(scenes.list, content: row)
            if scenes.isAllowed {
                HStack {
                    TextField("Name of a new scene", text: $scenes.name, prompt: Text("Work, Recording, Travel")).onSubmit(scenes.save)
                    Button("Save windows", action: scenes.save).disabled(!scenes.canSave)
                }
            } else {
                LabeledContent("Save windows") {
                    if model.hasAskedForAll || AccessMemory.shared.isForgotten {
                        Button("Open System Settings") { openURL(AccessMemory.settingsPage) }
                    } else {
                        Button("Allow access", action: model.requestAccessToAll)
                    }
                }
            }
            if scenes.isAllowed, scenes.notice != nil || scenes.step != nil {
                HStack {
                    Text(scenes.notice?.text ?? "").foregroundStyle(.secondary)
                    Spacer()
                    if let step = scenes.step { Button("Undo") { scenes.undo() }.help(step.help) }
                }
            }
        } header: { Text("Scenes") } footer: {
            SectionNote(LocalizedStringKey(note))
        }
        .onAppear(perform: scenes.checkAccess)
        // Somebody may have allowed it in System Settings and come back.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in scenes.checkAccess() }
        .onDisappear { scenes.leave() }
        .alert("Rename scene", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { scene in
            TextField("Name", text: $newName)
            Button("Rename") { scenes.rename(scene.id, to: newName) }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var note: String {
        if !scenes.isAllowed { return "A scene keeps where your windows are, to bring them back later. That needs \(AppAccess.system.name)." }
        if scenes.isFull { return "\(WindowScene.limit) scenes is the most jpy keeps. Delete one first." }
        let what = "A scene keeps where your windows are. Bringing it back opens and closes nothing."
        guard !scenes.list.isEmpty else { return what }
        let when = "The three dots can bring one back by itself when a display connects"
        return "\(what) \(when)\(model.isInUse ? "." : ", once Windows is on a page or in the header.")"
    }

    private func row(_ scene: WindowScene) -> some View {
        HStack(spacing: 12) {
            SceneDiagram(scene: scene, size: CGSize(width: 52, height: 26), fill: AnyShapeStyle(.secondary), outline: .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: scene.name).lineLimit(2)
                Text(scene.summary).font(.callout).foregroundStyle(.secondary)
                if let display = scene.comesWith { Text("By itself with \(display.name)").font(.callout).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 0)
            Button("Bring back") { scenes.bringBack(scene.id) }.disabled(!scenes.isAllowed || scenes.isWorking).accessibilityLabel("Bring back \(scene.name)")
            Menu("More for \(scene.name)", systemImage: "ellipsis.circle") {
                Button("Rename…") { (newName, renaming) = (scene.name, scene) }
                Button("Save again, as windows are now") { scenes.saveAgain(scene.id) }.disabled(!scenes.isAllowed)
                let displays = scenes.displays(for: scene)
                if !displays.isEmpty {
                    Picker("Bring back by itself", selection: Binding { scene.comesWith?.id } set: { id in scenes.bring(scene.id, with: displays.first { $0.id == id }) }) {
                        Text("Never").tag(String?.none)
                        ForEach(displays, id: \.id) { Text("When \($0.name) connects").tag(Optional($0.id)) }
                    }
                }
                Divider()
                Button("Delete", role: .destructive) { scenes.delete(scene.id) }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.vertical, 2)
    }
}
