import SwiftUI
import Testing
@testable import JPYKit

/// Something VoiceOver can read, drawn off screen with sample data.
@MainActor struct Screen: @MainActor CustomTestStringConvertible {
    let name: String
    let size: CGSize
    let view: @MainActor () -> AnyView

    var testDescription: String { name }

    static func panel(_ name: String, height: CGFloat = 240, _ change: @escaping @MainActor (Services) -> Void) -> Screen {
        Screen(name: name, size: CGSize(width: 760, height: height)) {
            let services = demoServices()
            services.state.phase = .open
            change(services)
            return AnyView(NotchRootView(services: services))
        }
    }

    static func settings(_ section: SettingsSection) -> Screen {
        Screen(name: "settings of \(section.title)", size: CGSize(width: 760, height: 1400)) {
            let navigation = SettingsNavigation()
            navigation.section = section
            navigation.showsMore = true
            return AnyView(SettingsView(services: demoServices(), navigation: navigation))
        }
    }

    static func half(_ activity: ActivityID) -> Screen {
        panel("\(activity.rawValue), half") { $0.preferences.values.pages = [Page(left: activity, right: activity == .devices ? .countdown : .devices)] }
    }

    static func demoServices() -> Services {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        return services
    }

    static let editors: [Screen] = [
        panel("date form") { $0.state.solo = .countdown; $0.countdown.edit($0.countdown.items[0]) },
        panel("time passed") { $0.state.solo = .countdown; $0.countdown.pageForNow = .passed },
        panel("script editor") { $0.state.solo = .prompter; $0.prompter.isEditing = true },
        panel("reading speed") { $0.state.solo = .prompter; $0.prompter.pane = .pace },
    ]
    static let search = panel("search", height: 440) { $0.state.tall = .quick }
    static let clipboard = panel("clipboard history", height: 440) { $0.state.tall = .clipboard }
    static let welcome = WelcomeStep.allCases.map { step in
        Screen(name: "welcome, \(step)", size: WelcomeView.size) { AnyView(WelcomePreview(step: step)) }
    }
    static let components = ActivityID.allCases.flatMap { activity in
        [panel(activity.rawValue) { $0.state.solo = activity }, half(activity)]
    }
    static let settingsPages = [SettingsSection.component(.countdown), .component(.devices), .component(.windows), .component(.prompter)].map(settings)

    static let all = components + editors + [search, clipboard] + welcome + settingsPages
    /// Checked for size too. The rest follow as their folders are fixed.
    static let sized = [ActivityID.countdown, .devices, .windows, .prompter].flatMap { activity in
        [panel(activity.rawValue) { $0.state.solo = activity }, half(activity)]
    } + editors + [search]

    func items() -> [AXItem] { AccessibilityTree.read(view(), size: size) }
}

@MainActor @Suite struct AccessibilityTests {
    /// How many nameless things a screen still has. Take a line out once it is fixed. Never add one.
    private static let known = ["tasks": 1]

    @Test(arguments: Screen.all) func everythingHasAName(_ screen: Screen) {
        let items = screen.items()
        #expect(items.count > 3, "The accessibility tree is empty, so this checked nothing.")
        let nameless = items.filter(\.lacksName)
        #expect(nameless.count <= Self.known[screen.name, default: 0], "\(nameless.map { "\($0.role) \($0.value) at \($0.frame)" })")
    }

    @Test func theCheckNoticesAMissingName() {
        let view = HStack {
            Button {} label: { Image(systemName: "curlybraces") }
            Button {} label: { Circle().frame(width: 20, height: 20) }
            Button("Named") {}
        }
        #expect(AccessibilityTree.read(view, size: CGSize(width: 200, height: 60)).filter(\.lacksName).count == 2)
    }

    @Test(arguments: Screen.sized) func targetsAreLargeEnough(_ screen: Screen) {
        // Text fields are easier to hit than they say, because the space around them takes clicks too.
        let small = screen.items().filter { $0.role == "AXButton" && $0.isEnabled && min($0.frame.width, $0.frame.height) < 23.5 }
        #expect(small.isEmpty, "\(small.map { "\($0.label) \($0.frame.size)" })")
    }

    @Test func valuesAreSpoken() throws {
        let devices = Screen.panel("devices") { $0.state.solo = .devices; $0.preferences.values.devicesOptions.warnBelow = 35 }.items()
        #expect(devices.first { $0.label == "Desk mouse" }?.value == "34 percent, low")
        #expect(devices.first { $0.label == "Maya's earbuds" }?.value == "Left 82 percent, Right 76 percent, Case 40 percent")

        let script = try #require(Screen.panel("script") { $0.state.solo = .prompter }.items().first { $0.label == "Script" })
        #expect(!script.value.isEmpty && script.actions.contains("increment") && script.actions.contains("press"))
        #expect(script.frame.height <= Theme.contentHeight)

        let welcome = Screen.welcome[3].items()
        #expect(welcome.contains { $0.label.hasPrefix("Search") && $0.value == "Not tried yet" })
    }

    @Test func onlyAChoiceIsCalledSelected() {
        let form = Screen.editors[0].items()
        #expect(form.first { $0.label == "Save" }?.isSelected == false)
        #expect(form.first { $0.label == "Trip" }?.isSelected == true)
        #expect(form.first { $0.label == "Birthday" }?.isSelected == false)
    }
}

@MainActor @Suite struct ContrastTests {
    private typealias RGB = SIMD3<Double>

    private func rgba(_ color: Color, increased: Bool) -> (RGB, Double) {
        Theme.$forcedContrast.withValue(increased) {
            guard let color = NSColor(color).usingColorSpace(.sRGB) else { return (RGB(), 0) }
            return (RGB(color.redComponent, color.greenComponent, color.blueComponent), color.alphaComponent)
        }
    }

    private func over(_ background: RGB, _ color: Color, opacity: Double = 1, increased: Bool = false) -> RGB {
        let (top, alpha) = rgba(color, increased: increased)
        return top * alpha * opacity + background * (1 - alpha * opacity)
    }

    /// WCAG 2.
    private func ratio(_ a: RGB, _ b: RGB) -> Double {
        func light(_ color: RGB) -> Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(color.x) + 0.7152 * linear(color.y) + 0.0722 * linear(color.z)
        }
        let (high, low) = (max(light(a), light(b)), min(light(a), light(b)))
        return (high + 0.05) / (low + 0.05)
    }

    /// The lightest part of a tile, where white text has the least contrast.
    private let tile = RGB(repeating: 0.125)
    private let tints: [(String, Color)] = [
        ("red", Theme.red), ("orange", Theme.orange), ("yellow", Theme.yellow), ("green", Theme.green), ("cyan", Theme.cyan), ("blue", Theme.blue), ("violet", Theme.violet), ("brand", Theme.brand),
    ]

    @Test(arguments: [false, true]) func textIsReadable(increased: Bool) {
        let raised = over(tile, Theme.raised, increased: increased), hovered = over(tile, Theme.raisedHover, increased: increased)
        for (name, background) in [("tile", tile), ("raised", raised), ("hovered", hovered)] {
            #expect(ratio(over(background, Theme.primary), background) >= 4.5, "primary on \(name)")
            #expect(ratio(over(background, Theme.secondary, increased: increased), background) >= 4.5, "secondary on \(name)")
        }
        for (name, background) in [("tile", tile), ("raised", raised)] {
            #expect(ratio(over(background, Theme.tertiary, increased: increased), background) >= 4.5, "tertiary on \(name)")
        }
    }

    @Test func coloursAreReadable() {
        for (name, tint) in tints {
            #expect(ratio(over(tile, tint), tile) >= 4.5, "\(name) on a tile")
            #expect(ratio(over(tile, tint), RGB()) >= 4.5, "black on \(name)")
            // Bars and rings fade to this at the bottom.
            #expect(ratio(over(tile, tint, opacity: 0.62), tile) >= 2.5, "\(name) at the end of a bar")
            let glow = over(tile, tint, opacity: 0.2)
            #expect(ratio(over(glow, Theme.secondary), glow) >= 4.5, "secondary on a \(name) glow")
        }
    }

    @Test func disabledIsStillReadable() {
        #expect(ratio(over(tile, Theme.primary, opacity: Theme.disabled), tile) >= 4.5)
        #expect(ratio(over(tile, Theme.secondary, opacity: Theme.disabled), tile) >= 3)
    }

    @Test func increaseContrastDoes() {
        for color in [Theme.secondary, Theme.tertiary, Theme.raised, Theme.raisedHover, Theme.track] {
            #expect(rgba(color, increased: true).1 > rgba(color, increased: false).1)
        }
    }
}
