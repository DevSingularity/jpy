import AppKit
import SwiftUI

struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences
    @State private var windowVisible = false
    @State private var preview = "volume"

    private var canReplaceSystemHUD: Bool {
        preferences.values.showsHUD &&
            (preferences.values.hudOptions.volume || preferences.values.hudOptions.brightness)
    }

    var body: some View {
        HUDPreview(options: preferences.values, selection: $preview)

        Section("Alerts") {
            Toggle("Sound and brightness alerts", isOn: $preferences.values.showsHUD)
            Group {
                Toggle("Volume", isOn: $preferences.values.hudOptions.volume)
                Toggle("Display brightness", isOn: $preferences.values.hudOptions.brightness)
                Toggle("Keyboard light", isOn: $preferences.values.hudOptions.keyboardLight)
                Toggle("Headphones", isOn: $preferences.values.hudOptions.headphones)
            }
            .disabled(!preferences.values.showsHUD)
        }

        Section("Battery") {
            Toggle("Show when power is connected or disconnected", isOn: $preferences.values.showsChargingHUD)
            Toggle("Low battery alert", isOn: $preferences.values.hudOptions.lowBattery)
            if preferences.values.hudOptions.lowBattery {
                Stepper("Alert at \(threshold.wrappedValue)%", value: threshold, in: 5...50)
            }
        }

        Section("Appearance") {
            Picker("Display", selection: $preferences.values.hudOptions.style) {
                ForEach(HUDStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Picker("Duration", selection: $preferences.values.hudOptions.duration) {
                ForEach(HUDDuration.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }

        Section {
            Toggle("Replace system alerts", isOn: $preferences.values.replacesSystemHUD)
                .disabled(!canReplaceSystemHUD)

            LabeledContent("Accessibility", value: monitor.accessibilityGranted ? "Granted" : "Not granted")
            if !monitor.accessibilityGranted {
                Button("Request accessibility access", action: monitor.requestAccessibility)
            } else if canReplaceSystemHUD && preferences.values.replacesSystemHUD && !monitor.mediaKeyTapAvailable {
                Text("Media keys are unavailable. macOS still handles volume and brightness.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Media keys")
        } footer: {
            SectionNote("Accessibility access lets jpy handle volume and brightness keys.")
        }
        .background {
            if monitor.isRunning {
                SettingsWindowVisibility { windowVisible = $0 }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .task(id: windowVisible) {
            guard windowVisible else { return }
            while !Task.isCancelled {
                monitor.checkAccessibility()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var threshold: Binding<Int> {
        Binding { Int((preferences.values.hudOptions.threshold * 100).rounded()) } set: {
            preferences.values.hudOptions.batteryThreshold = $0
        }
    }
}

private struct SettingsWindowVisibility: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> VisibilityView { VisibilityView() }

    func updateNSView(_ view: VisibilityView, context: Context) {
        view.changed = changed
    }

    final class VisibilityView: NSView {
        var changed: ((Bool) -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = window.map { window in
                NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                       object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.reportVisibility() }
                }
            }
            reportVisibility()
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        private func reportVisibility() {
            Task { @MainActor [weak self] in
                guard let self else { return }
                changed?(window?.occlusionState.contains(.visible) == true)
            }
        }
    }
}
