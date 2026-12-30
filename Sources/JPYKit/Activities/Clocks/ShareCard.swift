import AppKit
import SwiftUI

/// The picture people paste into a chat. Opaque to the edges, so it looks the same on any background.
struct ShareCard: View {
    static let width: CGFloat = 560
    private static let padding: CGFloat = 32

    let share: ClockShare

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if share.blocks.isEmpty { moment } else { freeTimes }
        }
        .padding(Self.padding)
        .frame(width: Self.width, alignment: .leading)
        .background(Theme.surface)
        .background(Theme.ink)
        .foregroundStyle(Theme.primary)
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    static func png(_ share: ClockShare) -> Data? {
        let renderer = ImageRenderer(content: ShareCard(share: share))
        renderer.scale = 2
        renderer.isOpaque = true
        // A height of half a pixel would leave a dark seam along the bottom.
        return renderer.cgImage.flatMap { $0.cropping(to: CGRect(x: 0, y: 0, width: $0.width, height: $0.height - 1)) }.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }

    private var places: [ClockPlace] { share.isSameTime ? [share.home] : [share.home, share.them] }

    private var moment: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach(places) { place in
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.city).font(.islandTitle).foregroundStyle(Theme.violet).lineLimit(1)
                    Text(share.format.time(share.moment, in: place.timeZone)).font(.islandHero).lineLimit(1).minimumScaleFactor(0.7)
                    Text(share.format.day(share.moment, in: place.timeZone)).font(.islandTitle).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private var freeTimes: some View {
        Text("When I'm free").font(.islandHero)
        ForEach(share.days, id: \.window) { day in
            VStack(alignment: .leading, spacing: 10) {
                Text(share.format.day(day.window.start, in: share.home.timeZone)).font(.islandValue)
                BandPair(plan: DayPlan(window: day.window, home: share.home, them: share.them),
                         scale: DayScale(window: day.window, width: Self.width - Self.padding * 2),
                         zone: share.them.timeZone, blocks: day.blocks, format: share.format, home: share.home.timeZone, rowHeight: 34)
                HStack(alignment: .top, spacing: 24) {
                    ForEach(places) { place in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(place.city).font(.islandTitle).foregroundStyle(Theme.violet).lineLimit(1)
                            ForEach(day.blocks, id: \.self) { block in
                                Text(share.times(block, at: place)).font(.islandTitle).lineLimit(2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}
