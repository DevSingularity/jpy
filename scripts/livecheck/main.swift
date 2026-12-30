// Runs the real notch and settings windows with sample data, far outside every display. See scripts/livecheck.sh.
import AppKit
@testable import JPYKit

let arguments = CommandLine.arguments
let folder = URL(fileURLWithPath: arguments[1]), mode = arguments[2]

NSApplication.shared.setActivationPolicy(.accessory)
keepLinksInside()
// Quits whatever happens, also with a stuck main thread.
DispatchQueue.global().asyncAfter(deadline: .now() + (isRunner ? 600 : 150)) { print("STOP: took too long"); exit(4) }
setvbuf(stdout, nil, _IOLBF, 0)
MainActor.assumeIsolated {
    let check = Check()
    Task { @MainActor in
        switch mode {
        case "behave": await check.behave()
        case "mishaps":
            check.fill()
            check.services.preferences.values.display = .every
            check.controller.start()
            await check.wait(1)
            pretendKeyboard()
            await check.mishaps()
        case "fullscreen":
            check.fill()
            check.services.preferences.values.display = .every
            check.controller.start()
            await check.wait(1)
            await check.fullscreen()
        case "windows": await check.windows()
        case "search": await check.search()
        case "rounds": await check.rounds()
        case "keys": await check.keys()
        case "memory": await check.memory()
        case "opening": await check.opening()
        case "launch": await check.launch()
        case "system": await check.system()
        case "speed-notch": await check.speedOfTheNotch()
        case "speed-motion": await check.speedOfTheMotion()
        case "speed-views": await check.speedOfTheViews()
        case "speed-search": await check.speedOfSearch()
        case "budgets": await check.budgets()
        case "letters": await check.earlyLetters()
        case _ where mode.hasPrefix("quit-"): await check.quit(mode)
        default: await check.idle(mode)
        }
        check.controller.close()
        if ["behave", "fullscreen", "windows", "search"].contains(mode) { print(mode + ": " + (check.failures == 0 ? "all good" : "\(check.failures) failed")) }
        exit(check.failures == 0 ? 0 : 1)
    }
    NSApp.run()
}
