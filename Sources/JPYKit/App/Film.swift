import AppKit
import SwiftUI

/// Draws every frame of a movement off screen, so motion can be judged frame by frame.
/// `JPY_FILM="open page"` records only those.
@MainActor
enum Film {
    private struct Take {
        var name: String
        var height: CGFloat = 240
        var setUp: (Services) -> Void = { _ in }
        /// What happens, and when, in milliseconds.
        var cues: [(at: Int, act: (Services) -> Void)]
    }

    private static func open(_ services: Services) { services.state.phase = .open }
    private static func close(_ services: Services) { (services.state.phase, services.state.solo, services.state.tall) = (.closed, nil, nil) }

    private static let takes = [
        Take(name: "open", cues: [(0, open)]),
        Take(name: "close", setUp: open, cues: [(0, close)]),
        Take(name: "interrupted", cues: [(0, open), (120, close)]),
        Take(name: "reopened", setUp: open, cues: [(0, close), (120, open)]),
        Take(name: "page", setUp: open, cues: [(0, { $0.select(page: 1) })]),
        Take(name: "back", setUp: { open($0); $0.select(page: 1) }, cues: [(0, { $0.select(page: 0) })]),
        Take(name: "tall", height: 440, setUp: open, cues: [(0, { $0.state.tall = .quick })]),
        Take(name: "item", height: 60, setUp: { $0.preferences.values.compactOrder = [.weather] }, cues: [(0, { $0.preferences.values.compactOrder = [.clocks] })]),
        Take(name: "bubble", height: 60, setUp: { $0.preferences.values.compactOrder = [.weather] }, cues: [(0, { $0.preferences.values.compactOrder = [.weather, .system] })]),
        Take(name: "alert", height: 60, setUp: { $0.preferences.values.compactOrder = [.weather] }, cues: [(0, { $0.hud.show(LimitAlert(tool: .claude, reason: .runsOut, remaining: 0.12).event, for: 60) })]),
        Take(name: "landing", height: 90, cues: [(0, { $0.state.landing = 1 })]),
    ]

    static func record(to folder: URL) {
        let wanted = ProcessInfo.processInfo.environment["JPY_FILM"]?.split(separator: " ").map(String.init)
        let isReduced = ProcessInfo.processInfo.environment["JPY_REDUCED"] != nil
        for take in takes where wanted?.contains(take.name) != false {
            let folder = folder.appending(path: take.name)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let services = Renderer.demoServices(), size = CGSize(width: 760, height: take.height)
            take.setUp(services)
            let window = Renderer.offscreen(NotchRootView(services: services).frame(width: size.width, height: size.height).background { Color(white: 0.5) }
                .environment(\._accessibilityReduceMotion, isReduced), size: size)
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            _ = window.contentView.flatMap(Renderer.snapshot)
            var cues = take.cues[...]
            // Building what comes first takes long in a debug build, and a movement starts with its first frame.
            cues.removeFirst().act(services)
            RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            _ = window.contentView.flatMap(Renderer.snapshot)
            let start = ProcessInfo.processInfo.systemUptime
            var frames: [(Int, Data)] = []
            while true {
                let now = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                if now > 700 { break }
                while let cue = cues.first, cue.at <= now { cue.act(services); cues.removeFirst() }
                if let picture = window.contentView.flatMap(Renderer.snapshot) { frames.append((now, picture)) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.004))
            }
            for (time, picture) in frames { try? picture.write(to: folder.appending(path: String(format: "%04d.png", time))) }
        }
    }
}
