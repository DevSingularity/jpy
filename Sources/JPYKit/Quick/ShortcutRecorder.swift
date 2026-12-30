import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Click, then press the new shortcut. Escape keeps the old one.
struct ShortcutRecorder: View {
    let title: String
    @Binding var key: HotKey?
    let others: [(name: String, key: HotKey)]
    let isUnavailable: Bool
    /// What to offer while another app has the shortcut.
    var free: [HotKey] = []
    let pause: (Bool) -> Void
    /// Only one records at a time, or the first to stop would turn the shortcuts back on under the other.
    @MainActor private static var stopRunning: () -> Void = {}
    @State private var isRecording = false
    @State private var held: NSEvent.ModifierFlags = []
    @State private var problem: ShortcutProblem?
    @State private var monitor: Any?
    @State private var hovering = false

    var body: some View {
        LabeledContent {
            HStack(spacing: 6) {
                Button { isRecording ? stop() : record() } label: { face }
                    .buttonStyle(.plain)
                    .onHover { hovering = $0 }
                    .accessibilityLabel(isRecording ? "Press the new shortcut" : "\(title) shortcut, \(key?.label ?? "none")")
                    .accessibilityHint("Records a new shortcut")
                Button("Clear \(title) shortcut", systemImage: "xmark.circle.fill") { stop(); problem = nil; key = nil }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .opacity(key == nil && !isRecording ? 0 : 1)
                    .disabled(key == nil && !isRecording)
            }
        } label: {
            Text(title)
            if let message { Caution(message) }
            if offers, let key {
                ShortcutOffers(title: title, free: free) { self.key = $0 }.padding(.vertical, 2)
                Text(ShortcutOffers.wayBack(key)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    /// Two of jpy's own can clash too, after an update brings a new one or preferences come from another Mac.
    private var clash: String? { others.first { $0.key == key }.map { ShortcutProblem.usedByJPY($0.name).message } }
    private var offers: Bool { problem == nil && clash == nil && isUnavailable && !free.isEmpty }
    private var message: String? {
        if offers, let key { return "\(ShortcutOffers.problem(key)) These are free:" }
        return problem?.message ?? clash ?? (isUnavailable && key != nil ? ShortcutProblem.usedByAnotherApp.message : nil)
    }

    private var face: some View {
        Text(isRecording ? (held.isEmpty ? "Press keys" : held.symbols) : key?.label ?? "Record")
            .font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(isRecording || key == nil ? .secondary : .primary)
            .frame(minWidth: 96, minHeight: 24)
            .background(.primary.opacity(hovering ? 0.12 : 0.07), in: .rect(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isRecording ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.12)), lineWidth: isRecording ? 2 : 1)
            }
            .contentShape(.rect)
    }

    private func record() {
        Self.stopRunning()
        Self.stopRunning = stop
        problem = nil
        isRecording = true
        pause(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            MainActor.assumeIsolated { take(event) }
            return nil
        }
    }

    private func stop() {
        guard isRecording else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        held = []
        isRecording = false
        pause(false)
    }

    private func take(_ event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.type == .keyDown else { return held = modifiers }
        guard !event.isARepeat else { return }
        if modifiers.isEmpty, event.keyCode == kVK_Escape { return stop() }
        if modifiers.isEmpty, event.keyCode == kVK_Delete { key = nil; return stop() }
        let new = HotKey(keyCode: event.keyCode, modifiers: modifiers)
        problem = new == key ? nil : ShortcutRules.problem(new, others: others, system: ShortcutRules.systemShortcuts(), isTaken: ShortcutRules.isTaken)
        guard problem == nil else { return }
        key = new
        stop()
    }
}

extension ShortcutRecorder {
    init(_ action: HotKeyCenter.Action, title: String? = nil, quick: QuickModel, preferences: Bindable<Preferences>) {
        self.init(title: title ?? preferences.wrappedValue.values.title(of: action), key: preferences.values[shortcut: action], others: preferences.wrappedValue.values.namedShortcuts(except: action),
                  isUnavailable: quick.unavailableShortcuts.contains(action), free: quick.freeShortcuts[action] ?? [], pause: quick.pauseShortcuts)
    }
}
