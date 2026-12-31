import AppKit
import SwiftUI

final class SettingsWindow: NSWindow {
    init(services: Services, navigation: SettingsNavigation) {
        let room = NSScreen.main?.visibleFrame.height ?? 680
        super.init(contentRect: CGRect(x: 0, y: 0, width: 760, height: min(680, room)),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        title = "jpy Settings"
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: SettingsView(services: services, navigation: navigation))
        contentMinSize = CGSize(width: 640, height: 420)
        center()
    }

    /// SwiftUI does not notice a closed window, so a preview would go on sampling behind it.
    override func close() {
        super.close()
        contentView = nil
        Showroom.close()
    }
}
