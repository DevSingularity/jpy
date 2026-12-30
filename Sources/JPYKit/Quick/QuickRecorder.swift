import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Waits for the keys that should run a result from any app. Escape goes back, Delete takes the old ones away.
struct QuickRecorder: View {
    let item: QuickItem
    let action: HotKeyCenter.Action
    let model: QuickModel
    @State private var held: NSEvent.ModifierFlags = []
    @State private var problem: ShortcutProblem?
    @State private var monitor: Any?

    var body: some View {
        let key = model.shortcut(of: action)
        Tile {
            VStack(spacing: 0) {
                QuickIcon(item: item, size: 40).frame(height: 56)
                Text(held.isEmpty ? "Press the new keys" : held.symbols).font(.islandValue).padding(.top, 8)
                Text(problem?.message ?? "They will run \(item.title) from any app.")
                    .font(.islandCaption)
                    .foregroundStyle(problem == nil ? Theme.secondary : Theme.orange)
                    .lineLimit(4)
                    .padding(.top, 4)
                if let key { Text("Now \(key.label). ⌫ takes it away.").font(.islandCaption).foregroundStyle(Theme.secondary).padding(.top, 8) }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityElement(children: .combine)
        .onAppear(perform: listen)
        .onDisappear(perform: stop)
        .onChange(of: problem) { _, problem in if let problem { AccessibilityNotification.Announcement(problem.message).post() } }
    }

    private func listen() {
        guard monitor == nil, !model.isDemo else { return }
        // Or a shortcut that is already in use would run instead.
        model.pauseShortcuts(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            MainActor.assumeIsolated { take(event) }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        model.pauseShortcuts(false)
    }

    private func take(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.type == .keyDown else { return held = modifiers }
        guard !event.isARepeat else { return }
        if modifiers.isEmpty, event.keyCode == kVK_Escape { return model.stopRecording() }
        if modifiers.isEmpty, event.keyCode == kVK_Delete { return _ = model.record(nil, for: action, of: item) }
        problem = model.record(HotKey(keyCode: event.keyCode, modifiers: modifiers), for: action, of: item)
    }
}
