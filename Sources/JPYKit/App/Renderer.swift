import AppKit
import SwiftUI

/// Draws real views off screen, so the interface can be checked without a display or permissions.
@MainActor
enum Renderer {
    static func renderScenes(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        func island(_ name: String, height: CGFloat = 240, _ configure: (Services) -> Void) {
            let services = demoServices()
            configure(services)
            let view = NotchRootView(services: services)
                .frame(width: 760, height: height)
                .background(Color(hex: 0x7A8791))
            write(view, size: CGSize(width: 760, height: height), to: folder.appending(path: "\(name).png"))
        }

        island("closed-idle", height: 60) { $0.preferences.values.compactOrder = [] }
        island("closed-one", height: 60) { $0.preferences.values.compactOrder = [.timer] }
        island("closed-two", height: 60) { _ in }
        for activity in ActivityID.closedChoices {
            island("closed-\(activity.rawValue)", height: 60) { $0.preferences.values.compactOrder = [activity] }
        }
        for (name, event) in HardwareMonitor.demoEvents {
            island("hud-\(name)", height: 60) { $0.hud.show(event, for: 60) }
        }
        island("hud-limit", height: 60) { $0.hud.show(LimitAlert(tool: .claude, reason: .runsOut, remaining: 0.12).event, for: 60) }
        for index in PreferenceValues().pages.indices {
            island("page-\(index + 1)") { $0.state.phase = .open; $0.state.pageIndex = index }
        }
        island("quick", height: 440) { $0.state.phase = .open; $0.state.tall = .quick }
        island("clipboard", height: 440) { $0.state.phase = .open; $0.state.tall = .clipboard }
        island("many-pages") { services in
            services.state.phase = .open
            [ActivityID.tasks, .notes, .clocks, .clipboard, .tools, .pulls, .script, .prompter].forEach { services.preferences.values.add($0) }
            services.state.pageIndex = 4
        }
        for activity in ActivityID.allCases {
            island("solo-\(activity.rawValue)") { $0.state.phase = .open; $0.state.solo = activity }
        }
        for isHalf in [true, false] {
            func calendar(_ name: String, _ show: (CalendarModel) -> Void) {
                island("calendar-\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf { services.state.pageIndex = 0 } else { services.state.solo = .calendar }
                    show(services.calendar)
                }
            }
            calendar("month") { $0.toggleMonth() }
            calendar("event") { $0.showDemoEvent() }
        }
        for isHalf in [true, false] {
            func script(_ name: String, _ show: (PrompterModel) -> Void) {
                island("prompter-\(name)\(isHalf ? "-half" : "")") { services in
                    services.state.phase = .open
                    if isHalf {
                        services.preferences.values.pages = [Page(left: .prompter, right: .timer)]
                        services.state.pageIndex = 0
                    } else { services.state.solo = .prompter }
                    show(services.prompter)
                }
            }
            script("reading") { $0.showDemoReading() }
            script("end") { $0.showDemoTake() }
            script("skipped") { $0.showDemoTake(); $0.showSkipped() }
        }
        island("tasks-note") { services in
            services.state.phase = .open
            services.state.solo = .tasks
            services.tasks.items.first { $0.note != nil }.map(services.tasks.toggleNote)
        }
        // Every component in each finished look, with the closed island and the page above.
        for look in Look.allCases {
            let services = demoServices()
            services.preferences.values.appearanceOptions = look.options
            (services.state.phase, services.state.openDisplay) = (.open, 2)
            write(LookSheet(services: services), size: LookSheet.size, to: folder.appending(path: "look-\(look.rawValue).png"))
        }
        func window(_ name: String, _ activity: ActivityID, isPinned: Bool = false, isTall: Bool = false) {
            let window = StandaloneWindow(activity: activity, isPinned: isPinned), size = StandaloneView.size(isTall: isTall)
            window.state.tall = isTall ? .clipboard : nil
            write(StandaloneView(window: window, services: demoServices()).frame(width: size.width, height: size.height).padding(30).background(Color(hex: 0x7A8791)),
                  size: CGSize(width: size.width + 60, height: size.height + 60), to: folder.appending(path: "window-\(name).png"))
        }
        for activity in ActivityID.allCases { window(activity.rawValue, activity, isPinned: activity.startsPinned) }
        window("clipboard-history", .clipboard, isTall: true)
        island("quick-component", height: 440) { $0.state.phase = .open; $0.state.tall = .quick; $0.quick.query = "clock" }
        island("quick-private", height: 440) { $0.state.phase = .open; $0.state.tall = .quick; $0.quick.options.showsRecent = false }
        island("quick-snippet", height: 440) { services in
            services.state.phase = .open
            services.state.tall = .quick
            services.quick.save(Snippet(name: "Long one", text: (1...40).map { "Line \($0) of a long text" }.joined(separator: "\n")))
            services.quick.query = "long one"
        }
        island("shelf-drop") { $0.state.phase = .open; $0.state.solo = .shelf; $0.state.isDropTarget = true }
        for (index, step) in WelcomeStep.allCases.enumerated() {
            write(WelcomePreview(step: step), size: WelcomeView.size, to: folder.appending(path: "welcome-\(index + 1).png"))
        }
        write(WelcomePreview(step: .choose, choosing: [.focus, .zones], city: ClockPlace(zone: "Asia/Kolkata", city: "Bengaluru")),
              size: WelcomeView.size, to: folder.appending(path: "welcome-city.png"))
        write(WelcomeCityPicker(clocks: demoServices().clocks) { _ in }.background(Color(nsColor: .windowBackgroundColor)), size: CGSize(width: 300, height: 180), to: folder.appending(path: "welcome-city-picker.png"))
        for isOneSided in [false, true] {
            let side = isOneSided ? "-left" : ""
            island("closed-join\(side)", height: 60) {
                ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.calendar], isOneSided)
                $0.calendar.showDemoCall(minutesLate: 4)
            }
            for session in [FocusSession.focus(minutes: 25), .rest(minutes: 5)] {
                island("closed-\(session.isFocus ? "break" : "focus")\(side)", height: 60) {
                    ($0.preferences.values.compactOrder, $0.preferences.values.keepsRightSideFree) = ([.timer], isOneSided)
                    $0.timer.showDemoEnd(of: session)
                }
            }
        }
        for section in SettingsSection.main + ActivityID.allCases.map(SettingsSection.component) {
            let services = demoServices()
            let navigation = SettingsNavigation()
            navigation.section = section
            write(SettingsView(services: services, navigation: navigation).frame(width: 760, height: 560).background(Color(nsColor: .windowBackgroundColor)).environment(\.colorScheme, .dark),
                  size: CGSize(width: 760, height: 560), to: folder.appending(path: "settings-\(section.title.lowercased().replacing(" ", with: "-")).png"))
        }
    }

    static func renderIconset(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: AppIcon())
                renderer.scale = CGFloat(points * scale) / 1024
                guard let image = renderer.cgImage else { continue }
                let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appending(path: name))
            }
        }
    }

    static func renderDiskImage(to folder: URL) {
        for scale in [1, 2] {
            let renderer = ImageRenderer(content: DiskImageBackground())
            renderer.scale = CGFloat(scale)
            guard let image = renderer.cgImage else { continue }
            let bitmap = NSBitmapImageRep(cgImage: image)
            bitmap.size = DiskImageBackground.size
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "background-\(scale).png"))
        }
    }

    private static func demoServices() -> Services {
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        return services
    }

    /// `JPY_SCENES="window- quick"` draws only the scenes that start that way.
    private static let wanted = ProcessInfo.processInfo.environment["JPY_SCENES"]?.split(separator: " ")

    private static func write(_ view: some View, size: CGSize, to url: URL) {
        guard wanted?.contains(where: { url.lastPathComponent.hasPrefix($0) }) != false else { return }
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        window.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        bitmap.size = size
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
