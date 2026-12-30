import AppKit
import SwiftUI
import Testing
@testable import JPYKit

@MainActor @Suite struct AppearanceTests {
    private typealias RGB = SIMD3<Double>
    typealias Surface = AppearanceOptions.Surface

    private static let pigments: [Pigment] = [.mac] + Hue.allCases.map { .hue($0) }
        + [0x000000, 0xFFFFFF, 0x0000FF, 0x00008B, 0xFF0000, 0x4B0082, 0x006400, 0x808080, 0x010000, 0x8B4513].map { .custom($0) }

    private func environment(_ palette: Palette = Palette(), in component: ActivityID? = nil, on surface: Surface = .black) -> EnvironmentValues {
        var values = EnvironmentValues()
        (values.palette, values.component, values.surface, values.colorScheme) = (palette, component, surface, .dark)
        return values
    }

    private func over(_ background: RGB, _ color: Color.Resolved, opacity: Double = 1) -> RGB {
        let alpha = Double(color.opacity) * opacity
        return RGB(Double(color.red), Double(color.green), Double(color.blue)) * alpha + background * (1 - alpha)
    }

    /// WCAG 2.
    private func ratio(_ a: RGB, _ b: RGB) -> Double {
        func light(_ color: RGB) -> Double { Color.Resolved(colorSpace: .sRGB, red: Float(color.x), green: Float(color.y), blue: Float(color.z)).luminance }
        let (high, low) = (max(light(a), light(b)), min(light(a), light(b)))
        return (high + 0.05) / (low + 0.05)
    }

    private func ink(_ surface: Surface) -> RGB { over(RGB(), Theme.ink.resolve(in: environment(on: surface))) }
    /// The lightest part of a tile.
    private func tile(_ surface: Surface) -> RGB { ink(surface) * (1 - surface.tile.top) + RGB(repeating: surface.tile.top) }

    // MARK: Contrast

    @Test(arguments: Surface.allCases) func everyColourSomeoneCanChooseIsReadable(surface: Surface) {
        let tile = tile(surface), ink = ink(surface)
        for pigment in Self.pigments {
            let values = environment(Palette(source: .one(pigment)), in: .timer, on: surface), tint = ActivityID.timer.tint.resolve(in: values)
            #expect(ratio(over(tile, tint), tile) >= 4.49, "\(pigment.rawValue) on a tile")
            #expect(ratio(over(ink, tint), ink) >= 4.49, "\(pigment.rawValue) while closed")
            #expect(ratio(over(tile, tint), RGB()) >= 4.49, "black on \(pigment.rawValue)")
            let glow = over(tile, tint, opacity: surface.glow)
            #expect(ratio(over(glow, Theme.secondary.resolve(in: values)), glow) >= 4.49, "secondary on a \(pigment.rawValue) glow")
        }
    }

    @Test(arguments: Surface.allCases) func whiteIsReadable(surface: Surface) {
        let values = environment(on: surface), tile = tile(surface)
        let raised = over(tile, Theme.raised.resolve(in: values)), hovered = over(tile, Theme.raisedHover.resolve(in: values))
        let secondary = Theme.secondary.resolve(in: values), tertiary = Theme.tertiary.resolve(in: values)
        for (name, background) in [("ink", ink(surface)), ("tile", tile), ("raised", raised), ("hovered", hovered)] {
            #expect(ratio(over(background, secondary), background) >= 4.5, "secondary on \(name)")
            if name != "hovered" { #expect(ratio(over(background, tertiary), background) >= 4.5, "tertiary on \(name)") }
        }
        #expect(ratio(over(tile, secondary, opacity: Theme.disabled), tile) >= 3)
    }

    @Test func aReadableColourIsLeftAlone() {
        for hue in Hue.allCases {
            let color = Color(hex: hue.hex).resolve(in: environment())
            #expect(color.readable(on: .black) == color)
        }
        // Lightened, but still blue.
        let blue = Color(hex: 0x0000FF).resolve(in: environment()).readable(on: .graphite)
        #expect(blue.blue > blue.red && blue.blue > blue.green)
    }

    // MARK: Palette

    private func color(_ color: Color, _ palette: Palette, in component: ActivityID?) -> Color.Resolved { color.resolve(in: environment(palette, in: component)) }
    private func plain(_ hex: UInt32) -> Color.Resolved { Color(hex: hex).resolve(in: environment()) }

    @Test func theFirstLookChangesNothing() {
        #expect(AppearanceOptions().palette == Palette())
        for component in [nil] + ActivityID.allCases.map(Optional.some) {
            for (tint, hue) in [(Theme.red, Hue.red), (Theme.orange, .orange), (Theme.yellow, .yellow), (Theme.green, .green), (Theme.cyan, .cyan), (Theme.blue, .blue), (Theme.violet, .violet), (Theme.brand, .brand)] {
                #expect(color(tint, Palette(), in: component) == plain(hue.hex), "\(hue) in \(component?.rawValue ?? "jpy")")
            }
        }
    }

    @Test func oneColourIsForWhatAComponentIsKnownBy() {
        let green = Palette(source: .one(.hue(.green))), white = Palette(source: .none)
        for activity in ActivityID.allCases where activity.hue != nil {
            #expect(color(activity.tint, green, in: activity) == plain(Hue.green.hex))
            #expect(color(activity.tint, green, in: nil) == plain(Hue.green.hex))
            #expect(color(activity.tint, white, in: activity) == plain(0xFFFFFF))
        }
        #expect(color(ActivityID.mirror.tint, green, in: .mirror) == plain(0xFFFFFF))
    }

    @Test func warningsStay() {
        for palette in [Palette(source: .none), Palette(source: .one(.hue(.green)))] {
            #expect(color(Theme.red, palette, in: .tasks) == plain(Hue.red.hex))
            #expect(color(Theme.orange, palette, in: .devices) == plain(Hue.orange.hex))
            #expect(color(Theme.red, palette, in: nil) == plain(Hue.red.hex))
        }
    }

    @Test func aWarningIsNeverInTheColourOfEverythingElse() {
        let orange = Palette(source: .one(.hue(.orange))), red = Palette(changes: [.tasks: .hue(.red)])
        #expect(color(Theme.orange, orange, in: .devices) == plain(Hue.red.hex))
        #expect(color(Theme.red, orange, in: .devices) == plain(Hue.red.hex))
        #expect(color(Theme.red, red, in: .tasks) == plain(Hue.orange.hex))
    }

    @Test func oneComponentCanHaveAnotherColour() {
        var options = AppearanceOptions(ownColours: ["weather": .custom(0xFFAACC)])
        #expect(color(ActivityID.weather.tint, options.palette, in: nil) == plain(0xFFAACC))
        #expect(color(ActivityID.clipboard.tint, options.palette, in: nil) == plain(Hue.cyan.hex))
        options.isWhiteWhileClosed = true
        #expect(color(ActivityID.weather.tint, options.closedPalette, in: nil) == plain(0xFFFFFF))
        #expect(color(ActivityID.weather.tint, options.palette, in: nil) == plain(0xFFAACC))
    }

    @Test func pigmentsAreReadStrictly() {
        for pigment in Self.pigments { #expect(Pigment(rawValue: pigment.rawValue) == pigment) }
        for bad in ["", "pink", "#FFF", "#GGGGGG", "#+12345", "FF0000", "#FF000000"] { #expect(Pigment(rawValue: bad) == nil, "\(bad)") }
        #expect(Pigment(Color(hex: 0x12AB9F)) == .custom(0x12AB9F))
    }

    // MARK: Displays

    private static let laptop = NotchDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982), housing: CGRect(x: 664, y: 950, width: 184, height: 32))
    private static let monitor = NotchDisplay(id: 2, frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), housing: nil)

    @Test func besideACameraNothingButTheContentsChanges() {
        var values = PreferenceValues()
        values.appearanceOptions = Look.accent.options
        let metrics = Self.laptop.metrics(values)
        #expect(!metrics.isFloating && NotchLayout.open(metrics) == NotchLayout.open(Self.laptop.metrics(PreferenceValues())))
        #expect(ink(.black) == RGB())

        // As it is drawn, in the middle of the header, where the camera is.
        func middle(hasCamera: Bool) -> NSColor? {
            let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
            services.preferences.values.appearanceOptions = Look.accent.options
            let place = IslandPlace(display: 1, metrics: NotchMetrics(notchWidth: 180, height: 32, hasNotch: hasCamera, isFloating: !hasCamera))
            TestWindows.refusesOtherProcesses
            let size = CGSize(width: 400, height: 50), host = NSHostingView(rootView: NotchRootView(services: services, place: place))
            let window = offscreen(host, size)
            defer { window.close() }
            host.layoutSubtreeIfNeeded()
            guard let picture = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return nil }
            host.cacheDisplay(in: host.bounds, to: picture)
            return picture.colorAt(x: picture.pixelsWide / 2, y: picture.pixelsHigh * 20 / 50)?.usingColorSpace(.sRGB)
        }
        let beside = middle(hasCamera: true), without = middle(hasCamera: false)
        #expect(beside?.alphaComponent == 1 && beside.map { max($0.redComponent, $0.greenComponent, $0.blueComponent) } == 0)
        #expect((without?.redComponent ?? 0) > 0.1)
    }

    @Test func aFloatingIslandStillReachesTheEdge() throws {
        var values = PreferenceValues()
        values.appearanceOptions.outline = .floating
        let metrics = Self.monitor.metrics(values), item = CompactItem(activity: .calendar, symbol: "calendar", tint: ActivityID.calendar.tint, text: "5m")
        let layouts = [NotchLayout.open(metrics), .open(metrics, isTall: true), .closed(metrics, items: [], hud: nil), .closed(metrics, items: [item], hud: nil, hasJoin: true),
                       .closed(metrics, items: [item, item], hud: nil), .closed(metrics, items: [item], hud: nil, isOneSided: true)]
        for layout in layouts {
            #expect(layout.isFloating)
            // The room above belongs to it, so throwing the pointer at the edge still hits.
            #expect(layout.windowFrame(on: Self.monitor).maxY == Self.monitor.frame.maxY)
            #expect(layout.islandFrame(on: Self.monitor).maxY == Self.monitor.frame.maxY)
            #expect(layout.windowSize.height == layout.size.height + NotchLayout.floatingLift)
        }
        let join = try #require(layouts[3].joinFrame(on: Self.monitor))
        #expect(layouts[3].islandFrame(on: Self.monitor).contains(join) && join.maxY == Self.monitor.frame.maxY)
        #expect(!NotchLayout.open(Self.monitor.metrics(PreferenceValues())).isFloating)
    }

    /// The island measures the text it shows. Measured in the other letters it could be cut off.
    @Test func theIslandMeasuresTheLettersItShows() {
        func wing(_ letters: AppearanceOptions.Letters) -> CGFloat {
            var metrics = NotchMetrics.sample
            metrics.letters = letters
            return NotchLayout.closed(metrics, items: [CompactItem(activity: .timer, symbol: "timer", tint: Theme.orange, text: "Up next, 14 minutes")], hud: nil).wing
        }
        for letters in AppearanceOptions.Letters.allCases {
            let text = NSHostingView(rootView: Text("Up next, 14 minutes").font(.islandTitle).fontDesign(letters.design)).fittingSize.width
            #expect(wing(letters) >= text + 12)
        }
        #expect(wing(.standard) != wing(.rounded))
    }

    // MARK: Saved, shared and reset

    @Test(arguments: Look.allCases) func aLookTravelsInASetup(look: Look) throws {
        var values = PreferenceValues()
        values.appearanceOptions = look.options
        values.appearanceOptions.componentColours = [.timer: .hue(.violet), .notes: .custom(0x12AB9F)]
        let read = try SetupFile(SetupFile(Setup(name: "Mine", fields: values.fields)).data)
        #expect(PreferenceValues().setting(read.fields).appearanceOptions == values.appearanceOptions)
    }

    @Test func aBrokenColourInAFileIsLeftOut() throws {
        let options: [String: Any] = ["appearanceOptions.accent": "pink", "appearanceOptions.surface": "glass", "appearanceOptions.ownColours": ["timer": "#12"], "appearanceOptions.letters": "standard"]
        let read = try SetupFile(JSONSerialization.data(withJSONObject: ["format": "jpy-setup", "version": 1, "name": "Odd", "options": options]))
        #expect(read.skipped == 3 && PreferenceValues().setting(read.fields).appearanceOptions == AppearanceOptions(letters: .standard))
    }

    @Test func resettingAComponentTakesItsColourAlong() {
        var values = PreferenceValues()
        values.appearanceOptions.componentColours = [.timer: .hue(.violet), .notes: .hue(.red)]
        values.reset(.timer)
        #expect(values.appearanceOptions.componentColours == [.notes: .hue(.red)])
    }
}
