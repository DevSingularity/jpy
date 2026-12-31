import AppKit
import SwiftUI

/// Pictures of every component with sample data. The real ones would start the camera and read your calendar.
@MainActor
enum Showroom {
    private static var kept: Services?
    private static var services: Services {
        if let kept { return kept }
        let services = Services(preferences: Preferences(defaults: nil), isDemo: true)
        services.loadDemo()
        // Some only prepare what to show there when they are chosen for it.
        services.preferences.values.compactOrder = ActivityID.closedChoices
        kept = services
        return services
    }
    private static var pictures: [Key: NSImage] = [:]

    private struct Key: Hashable {
        let activity: ActivityID
        let size: ActivitySize
        let appearance: AppearanceOptions
    }

    /// The one that is drawn last so far. The next one waits for it.
    private static var line: Task<Void, Never>?
    private static var visit = 0
    /// How many wait for their turn. The renderer waits for them.
    private(set) static var waiting = 0

    /// A second set of every component and up to 60 MB of pictures, which only Settings needs.
    static func close() {
        (kept, pictures, line) = (nil, [:], nil)
        visit += 1
    }

    static var isOpen: Bool { kept != nil || !pictures.isEmpty }

    /// What it shows beside the camera.
    static func compact(_ activity: ActivityID) -> CompactItem? { services.model(for: activity).compact }

    /// nil until it has been drawn.
    static func kept(_ activity: ActivityID, _ size: ActivitySize, _ appearance: AppearanceOptions) -> NSImage? {
        pictures[Key(activity: activity, size: size, appearance: appearance)]
    }

    /// One at a time, with room for clicks and scrolling between them. Cancelled before its turn, or after Settings closed, it draws nothing.
    static func draw(_ activity: ActivityID, _ size: ActivitySize, _ appearance: AppearanceOptions) async {
        guard kept(activity, size, appearance) == nil else { return }
        let before = line, visit = visit
        waiting += 1
        defer { waiting -= 1 }
        let turn = Task {
            await before?.value
            // Yielding is not enough: the main queue would run all of them before the window is drawn.
            guard (try? await Task.sleep(for: .milliseconds(4))) != nil, visit == Self.visit else { return }
            _ = picture(activity, size, appearance)
        }
        line = turn
        await withTaskCancellationHandler { await turn.value } onCancel: { turn.cancel() }
    }

    static func picture(_ activity: ActivityID, _ size: ActivitySize, _ appearance: AppearanceOptions) -> NSImage {
        let key = Key(activity: activity, size: size, appearance: appearance)
        if let picture = pictures[key] { return picture }
        // Trying colours makes many. A few looks of every component are enough to keep.
        if pictures.count > 80 { pictures = [:] }
        services.preferences.values.appearanceOptions = appearance
        // The script breaks its lines when it appears, which is too late for a picture.
        if activity == .prompter { services.prompter.breakLines(isFull: size == .full) }
        let extent = CGSize(width: size == .full ? Theme.fullWidth : Theme.halfWidth, height: Theme.contentHeight)
        let host = NSHostingView(rootView: services.view(for: activity, size: size).foregroundStyle(Theme.primary).appearance(appearance, hasCamera: false).environment(\.colorScheme, .dark)
            .frame(width: extent.width, height: extent.height))
        host.frame = CGRect(origin: .zero, size: extent)
        // Never shown. Some views only draw inside a window.
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let image = NSImage(size: extent)
        if let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(extent.width * 2), pixelsHigh: Int(extent.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            bitmap.size = extent
            host.cacheDisplay(in: host.bounds, to: bitmap)
            image.addRepresentation(bitmap)
        }
        pictures[key] = image
        return image
    }
}

/// Fills the width it gets. An empty tile holds its place until it is drawn.
struct ComponentPicture: View {
    let activity: ActivityID
    var size = ActivitySize.half
    var appearance = AppearanceOptions()
    @State private var drawn = 0

    var body: some View {
        // Read, so a new picture draws again.
        let _ = drawn, width = size == .full ? Theme.fullWidth : Theme.halfWidth
        Group {
            if let picture = Showroom.kept(activity, size, appearance) {
                Image(nsImage: picture).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous).fill(Theme.surface)
            }
        }
        .aspectRatio(width / Theme.contentHeight, contentMode: .fit)
        .accessibilityHidden(true)
        .task(id: Wanted(activity: activity, size: size, appearance: appearance)) {
            await Showroom.draw(activity, size, appearance)
            drawn += 1
        }
    }

    private struct Wanted: Hashable {
        let activity: ActivityID, size: ActivitySize, appearance: AppearanceOptions
    }
}

/// The closed notch with this component beside a camera. Empty when it has nothing to show there.
struct ClosedLook: View {
    let activity: ActivityID
    let appearance: AppearanceOptions
    /// Smaller to fit into this, and never larger than the notch.
    var maxWidth = CGFloat.infinity
    var maxScale: CGFloat = 1

    /// The camera is narrower than a real one, so what is beside it can be read in a small picture.
    private var metrics: NotchMetrics { NotchMetrics(notchWidth: 116, height: 32, hasNotch: true, letters: appearance.letters) }

    var body: some View {
        let items = ActivityID.closedChoices.contains(activity) ? [Showroom.compact(activity)].compactMap { $0 } : []
        let layout = NotchLayout.closed(metrics, items: items, hud: nil), shape = NotchShape(flare: layout.flare, radius: layout.radius), scale = min(maxScale, maxWidth / layout.size.width)
        ClosedIsland(layout: layout, content: ClosedContent(items: items)) {}
            .padding(.horizontal, layout.flare)
            .frame(width: layout.size.width, height: layout.size.height)
            .background(Theme.ink, in: shape)
            .clipShape(shape)
            .scaleEffect(scale)
            .frame(width: layout.size.width * scale, height: layout.size.height * scale)
            .environment(\.palette, appearance.closedPalette)
            .environment(\.colorScheme, .dark)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
