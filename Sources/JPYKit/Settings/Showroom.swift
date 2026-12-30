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
        kept = services
        return services
    }
    private static var pictures: [Key: NSImage] = [:]

    private struct Key: Hashable {
        let activity: ActivityID
        let size: ActivitySize
        let appearance: AppearanceOptions
    }

    /// A second set of every component and up to 60 MB of pictures, which only Settings needs.
    static func close() { (kept, pictures) = (nil, [:]) }

    static var isOpen: Bool { kept != nil || !pictures.isEmpty }

    /// What it shows beside the camera.
    static func compact(_ activity: ActivityID) -> CompactItem? { services.model(for: activity).compact }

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

/// Fills the width it gets.
struct ComponentPicture: View {
    let activity: ActivityID
    var size = ActivitySize.half
    var appearance = AppearanceOptions()

    var body: some View {
        Image(nsImage: Showroom.picture(activity, size, appearance)).resizable().interpolation(.high).aspectRatio(contentMode: .fit).accessibilityHidden(true)
    }
}
