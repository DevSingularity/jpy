import AppKit
import SwiftUI

struct HUDSettings: View {
    let monitor: HardwareMonitor
    @Bindable var preferences: Preferences
    @State private var windowVisible = false

    var body: some View {
        Section {
            Toggle("Show hardware alerts", isOn: $preferences.values.showsHUD)
            Toggle(isOn: $preferences.values.hudOptions.showsLevels) {
                Text("Show volume and brightness")
                if !preferences.values.replacesSystemAlerts { Text("macOS shows its own too, until you turn on Replace system alerts.") }
            }
            .disabled(!preferences.values.showsHUD)
            Toggle("Show when power is plugged in or out", isOn: $preferences.values.showsChargingHUD)
                .disabled(!preferences.values.showsHUD)
        }

        Section {
            Toggle("Replace system alerts", isOn: $preferences.values.replacesSystemAlerts)

            LabeledContent("Accessibility") {
                if monitor.accessibilityGranted { Text("Allowed") } else { Button("Allow", action: monitor.requestAccessibility) }
            }
            if !monitor.accessibilityGranted, AccessMemory.shared.isForgotten { Caution(AccessMemory.explanation) }
            if monitor.accessibilityGranted, preferences.values.replacesSystemAlerts, !monitor.mediaKeyTapAvailable {
                Caution("The media keys are not available, so macOS handles volume and brightness.")
            }
        } footer: {
            SectionNote("jpy needs Accessibility to handle the volume and brightness keys.")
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
