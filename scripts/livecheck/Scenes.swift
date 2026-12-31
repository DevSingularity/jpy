import AppKit
@testable import JPYKit

/// macOS pulls a window with a title back into sight.
private final class FarWindow: NSWindow {
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

/// macOS answers about our own windows on the thread that asks, and those may move only on the main one. Other apps answer by themselves.
private struct OwnWindow: OpenWindow {
    let window: AccessibleWindow
    var app: String { window.app }
    var title: String? { DispatchQueue.main.sync { window.title } }
    var frame: CGRect? { DispatchQueue.main.sync { window.frame } }
    func place(_ target: CGRect, inside area: CGRect?) { DispatchQueue.main.sync { window.place(target, inside: area) } }

    static func all() -> [any OpenWindow] {
        DispatchQueue.main.sync { AccessibleWindow.windows(of: getpid(), app: "livecheck") }.map(OwnWindow.init).filter { $0.title?.hasPrefix("Scene ") == true }
    }
}

/// The real calls behind scenes, on windows of this process. macOS allows that without a permission.
extension Check {
    func scenes() async {
        // macOS then answers with the app itself in place of its windows.
        guard !DisplayArrivals.isMacLocked() else { return print("  skip  scenes, because the Mac is locked") }
        // Far to the right: past the left edge macOS lets no window get narrower.
        let start = [CGRect(x: 19000, y: 300, width: 500, height: 332), CGRect(x: 19600, y: 300, width: 500, height: 332)]
        let windows = start.enumerated().map { index, frame in
            let window = FarWindow(contentRect: frame, styleMask: [.titled, .resizable, .miniaturizable], backing: .buffered, defer: false)
            (window.isReleasedWhenClosed, window.title, window.minSize) = (false, "Scene \(index)", CGSize(width: 300, height: 200))
            window.setFrame(frame, display: false)
            window.orderFrontRegardless()
            return window
        }
        await wait(0.3)
        let keeper = SceneKeeper { OwnWindow.all() }
        // Displays only matter for windows that have to stay in sight, and these are far from any.
        let displays = SceneDisplay.connected()
        guard let scene = await keeper.scene(UUID(), named: "Work", on: displays) else { return expect("a scene of two real windows", false) }
        expect("a scene of two real windows", scene.windows.count == 2 && scene.windows.allSatisfy { $0.mark != nil } && Set(scene.windows.map(\.mark)).count == 2, "\(scene.windows)")

        let moved = [CGRect(x: 19600, y: 700, width: 420, height: 400), CGRect(x: 18500, y: -100, width: 640, height: 410)]
        zip(windows, moved).forEach { $0.setFrame($1, display: false) }
        windows[1].orderFrontRegardless()
        let answer = await keeper.bringBack(scene, on: displays, gap: 0)
        expect("both are back, each by its title", answer == .init(placed: 2, total: 2) && windows.map(\.frame) == start, "\(answer) \(windows.map(\.frame))")
        let undone = await keeper.undo(on: displays, gap: 0)
        expect("undo puts them where they were", undone.placed == 2 && windows.map(\.frame) == moved, "\(undone) \(windows.map(\.frame))")

        windows[0].orderOut(nil)
        let rest = await keeper.bringBack(scene, on: displays, gap: 0)
        expect("one that is closed is left out", rest == .init(placed: 1, total: 2) && windows[1].frame == start[1] && !windows[0].isVisible, "\(rest) \(windows.map(\.frame))")
        windows[1].orderOut(nil)
    }
}
