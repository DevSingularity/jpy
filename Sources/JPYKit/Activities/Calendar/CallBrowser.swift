import AppKit
import UniformTypeIdentifiers

/// A browser on this Mac that calls can open in.
struct CallBrowser: Identifiable, Equatable {
    /// Its bundle identifier, so an update or a move does not lose the choice.
    let id: String
    let name: String
    let url: URL

    enum Step: Equatable {
        /// The app a link belongs to, such as FaceTime.
        case ownApp
        case browser(URL)
        case usual
    }

    /// What to try, in order. Without a choice, or once the chosen browser is gone, macOS decides alone.
    static func steps(for choice: String?, among browsers: [CallBrowser]) -> [Step] {
        guard let chosen = browsers.first(where: { $0.id == choice }) else { return [.usual] }
        return [.ownApp, .browser(chosen.url), .usual]
    }

    @MainActor static func installed() -> [CallBrowser] {
        // Terminals and editors open one or the other. Only a browser opens both.
        let pages = Set(NSWorkspace.shared.urlsForApplications(toOpen: UTType.html))
        let apps = URL(string: "https://example.com").map(NSWorkspace.shared.urlsForApplications(toOpen:)) ?? []
        return list(apps.filter(pages.contains).compactMap { url in
            Bundle(url: url)?.bundleIdentifier.map { CallBrowser(id: $0, name: url.deletingPathExtension().lastPathComponent, url: url) }
        })
    }

    /// Each browser once, also with two copies of it on the Mac.
    static func list(_ found: [CallBrowser]) -> [CallBrowser] {
        found.reduce(into: []) { list, browser in if !list.contains(where: { $0.id == browser.id }) { list.append(browser) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static let samples = [("com.apple.Safari", "Safari"), ("com.google.Chrome", "Google Chrome"), ("org.mozilla.firefox", "Firefox")]
        .map { CallBrowser(id: $0.0, name: $0.1, url: URL(fileURLWithPath: "/Applications/\($0.1).app")) }
}
