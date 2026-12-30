import SwiftUI

/// One click away from a shortcut that works, for when another app has the usual one.
struct ShortcutOffers: View {
    let title: String
    let free: [HotKey]
    let pick: (HotKey) -> Void

    static func problem(_ key: HotKey) -> String { "Another app uses \(key.label)." }
    static func wayBack(_ key: HotKey) -> String { "Or free \(key.label) in that app, such as Raycast, and come back." }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(free, id: \.label) { key in
                Button(key.label) { pick(key) }
                    .accessibilityLabel("Use \(key.label) for \(title)")
            }
        }
        .controlSize(.small)
        .fixedSize()
    }
}
