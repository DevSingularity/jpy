import AppKit
import SwiftUI

/// A plain Mac window with the island drawn into its title bar.
@MainActor
enum WelcomeWindow {
    static func make(services: Services, finish: @escaping () -> Void) -> NSWindow {
        make(WelcomeView(services: services, finish: finish))
    }

    static func make(_ view: some View) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: WelcomeView.size), styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Welcome to jpy"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        // The island belongs in the title bar, not below it.
        host.safeAreaRegions = []
        window.contentView = host
        window.center()
        return window
    }
}
