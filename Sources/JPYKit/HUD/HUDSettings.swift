import AppKit
import SwiftUI

struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences
    @State private var windowVisible = false

    var body: some View {
        Section("Alerts") {
            Toggle("Show hardware alerts", isOn: $preferences.values.showsHUD)
            Toggle("Show when power is connected or disconnected", isOn: $preferences.values.showsChargingHUD)
                .disabled(!preferences.values.showsHUD)
        }

        Section {
            Toggle("Replace system alerts", isOn: $preferences.values.replacesSystemHUD)
                .disabled(!preferences.values.showsHUD)

            LabeledContent("Accessibility", value: monitor.accessibilityGranted ? "Granted" : "Not granted")
            if !monitor.accessibilityGranted {
                if AccessMemory.shared.isForgotten { Text(AccessMemory.explanation).foregroundStyle(.secondary) }
                Button("Request accessibility access", action: monitor.requestAccessibility)
            } else if preferences.values.showsHUD && preferences.values.replacesSystemHUD && !monitor.mediaKeyTapAvailable {
                Text("Media keys are unavailable. macOS still handles volume and brightness.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Media keys")
        } footer: {
            Text("Accessibility access lets jpy handle volume and brightness keys.")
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
