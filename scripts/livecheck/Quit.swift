import AppKit
import SwiftUI
@testable import JPYKit

nonisolated(unsafe) private var waitsForSheet = false
/// When Quit was chosen, for the last line this process prints.
nonisolated(unsafe) private var quitAt = 0.0

extension Check {
    /// Quits the way the menu does, with the real app delegate, in the middle of `mode`. Reaching the end of the process is the check.
    func quit(_ mode: String) async {
        // An ordinary window could come to the front of somebody at the Mac.
        guard nobodyTypes || !["quit-settings", "quit-sheet", "quit-welcome"].contains(mode) else { return print("  skip  \(mode), the screen is not locked") }
        let app = AppDelegate(isDemo: true, services: services)
        NSApp.delegate = app
        pretendKeyboard()
        fill()
        controller.start()
        await wait(1)
        pointer = CGPoint(x: Self.laptop.axis, y: 900)
        let windows = makeWindows()
        var kept: [NSWindow] = []
        func show(_ window: NSWindow) {
            window.setFrameOrigin(CGPoint(x: -20000, y: 0))
            window.orderFrontRegardless()
            kept.append(window)
        }
        switch mode {
        case "quit-closed": break
        case "quit-opening": controller.show(on: laptop); await wait(0.05)
        case "quit-open": await open()
        case "quit-closing": await open(); controller.close(); await wait(0.05)
        case "quit-search": controller.toggle(.quick); await wait(0.5); services.quick.query = "clock"
        case "quit-clipboard": controller.toggle(.clipboard); await wait(0.5)
        case "quit-typing": await open(); services.calendar.draft = .init(text: "Lunch"); await wait(0.3)
        case "quit-windows": ActivityID.allCases.forEach { windows.show($0) }; await wait(0.5)
        case "quit-script":
            services.preferences.values.prompterOptions.hidesFromScreenSharing = true
            windows.show(.prompter)
            await wait(0.3)
            services.prompter.toggle(holding: windows.open[.prompter]!.state)
            await wait(0.3)
        case "quit-settings", "quit-sheet":
            let window = NSWindow(contentRect: CGRect(x: -20000, y: 0, width: 760, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(services: services, navigation: SettingsNavigation()))
            show(window)
            await wait(0.5)
            guard mode == "quit-sheet" else { break }
            // As the editor of a snippet.
            let host = NSHostingView(rootView: SheetOwner())
            window.contentView = host
            expect("a sheet is open", await until { window.attachedSheet != nil } != nil)
        case "quit-welcome": show(WelcomeWindow.make(WelcomeView(model: WelcomeModel(services: services)) {})); await wait(0.5)
        case "quit-alert": services.hud.show(LimitAlert(source: .claude, reason: .runsOut, remaining: 0.12).event, for: 5); await wait(0.3)
        case "quit-timer": services.timer.startFocus(); await wait(0.3)
        default: expect("\(mode) is known", false)
        }
        print(mode)
        guard failures == 0 else { return }
        if let window = kept.last, let sheet = window.attachedSheet {
            // macOS ignores Quit while a sheet is open, and jpy keeps it that way.
            waitsForSheet = true
            atexit { if waitsForSheet { print("  FAIL  quit with a sheet open"); _exit(1) } }
            NSApp.terminate(nil)
            await wait(1)
            waitsForSheet = false
            expect("Quit waits for the sheet, as in every app", window.attachedSheet === sheet)
            window.endSheet(sheet)
            expect("the sheet closes", await until { window.attachedSheet == nil } != nil)
            guard failures == 0 else { return }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5) { print("  FAIL  \(mode): still there after 5 s"); _exit(1) }
        atexit { print(String(format: "  ok    quit in %.0f ms", (CACurrentMediaTime() - quitAt) * 1000)) }
        quitAt = CACurrentMediaTime()
        NSApp.terminate(nil)
        await wait(20)
        withExtendedLifetime((app, kept)) {}
    }
}

private struct SheetOwner: View {
    @State private var isShown = true
    var body: some View { Color.clear.sheet(isPresented: $isShown) { Text("A sheet").frame(width: 300, height: 200) } }
}
