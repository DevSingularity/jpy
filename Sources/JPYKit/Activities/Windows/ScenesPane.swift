import SwiftUI

/// Takes the place of the layouts on the tile.
struct ScenesPane: View {
    @Bindable var scenes: ScenesModel
    let size: ActivitySize
    @FocusState private var focused: WindowScene.ID?

    var body: some View {
        VStack(spacing: 8) {
            header.frame(height: 18)
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            IconButton(symbol: "chevron.left", label: "Back to layouts") { scenes.isShown = false }.padding(.leading, -8)
            // On half a tile, what happened takes the place of the title.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { title; Spacer(minLength: 0); notice }
                if scenes.notice != nil { HStack(spacing: 0) { Spacer(minLength: 0); notice } } else { title }
            }
            .padding(.trailing, scenes.isNaming ? 6 : 4)
            if let step = scenes.step, !scenes.isNaming { UndoButton(help: step.help) { scenes.undo() } }
            if !scenes.isNaming, !scenes.list.isEmpty {
                IconButton(symbol: "plus", label: scenes.isFull ? "Delete a scene first. jpy keeps \(WindowScene.limit)." : "Save windows as a scene", action: scenes.startNaming).disabled(scenes.isFull)
            }
        }
        .padding(.trailing, -6)
    }

    private var title: some View { Text("Scenes").font(.islandTitle).fixedSize() }

    @ViewBuilder
    private var notice: some View {
        if let notice = scenes.notice {
            Text(notice.text).font(.islandCaption).foregroundStyle(notice.isProblem ? Theme.orange : Theme.secondary).fixedSize()
        }
    }

    @ViewBuilder
    private var content: some View {
        if scenes.isNaming {
            form
        } else if scenes.list.isEmpty {
            Notice(symbol: "macwindow.badge.plus", title: "Keep where your windows are", actionTitle: "Save windows", action: scenes.startNaming)
        } else {
            FadingScroll(bleeds: true) { rows }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TimerNameField(question: "Name of this scene", text: $scenes.name, submit: scenes.save) { scenes.isNaming = false }
                Button("Save", action: scenes.save).buttonStyle(IslandButtonStyle(kind: .filled)).disabled(!scenes.canSave)
            }
            Text("Keeps the place and size of every window you see now. Nothing is opened or closed when it comes back.")
                .font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 4)
    }

    private var rows: some View {
        let columns = size == .full ? 2 : 1
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 4) {
            ForEach(scenes.list) { SceneRow(scene: $0, scenes: scenes).focused($focused, equals: $0.id) }
        }
        .arrowKeys(through: scenes.list.map(\.id), columns: columns, focus: $focused, remove: scenes.delete)
    }
}

private struct SceneRow: View {
    let scene: WindowScene
    let scenes: ScenesModel

    var body: some View {
        Button { scenes.bringBack(scene.id) } label: {
            HStack(spacing: 8) {
                SceneDiagram(scene: scene, fill: AnyShapeStyle(Theme.lit(ActivityID.windows.tint)))
                Text(scene.name).font(.islandBody).foregroundStyle(Theme.primary).lineLimit(1)
                Spacer(minLength: 4)
                if scene.comesWith != nil { Image(systemName: "display").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary).accessibilityHidden(true) }
                Text(WindowScene.count(scene.windows.count)).font(.islandCaption).foregroundStyle(Theme.secondary).fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
        }
        .buttonStyle(ChipStyle(radius: 8))
        .disabled(scenes.isWorking)
        .contextMenu {
            Button("Bring back \(scene.name)") { scenes.bringBack(scene.id) }
            Button("Save \(scene.name) again, as windows are now") { scenes.saveAgain(scene.id) }
            Divider()
            Button("Delete \(scene.name)", role: .destructive) { scenes.delete(scene.id) }
        }
        .help(["Bring back \(scene.name)", scene.comesWith.map { "Comes back by itself with \($0.name)" }].compactMap { $0 }.joined(separator: "\n"))
        .accessibilityLabel("Bring back \(scene.name)")
        .accessibilityValue([scene.summary, scene.comesWith.map { "by itself with \($0.name)" }].compactMap { $0 }.joined(separator: ", "))
    }
}

extension ScenesModel.Step {
    var help: String {
        switch self {
        case .windows: "Put the windows back where they were before"
        case .deleted(let scene, _): "Bring back \(scene.name) to the list"
        case .replaced(let scene): "Keep \(scene.name) as it was"
        }
    }
}
