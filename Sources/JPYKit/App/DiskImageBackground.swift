import SwiftUI

/// What Finder shows behind the two icons in the disk image. `scripts/disk-image-window.py` places the icons.
struct DiskImageBackground: View {
    static let size = CGSize(width: 600, height: 380)

    var body: some View {
        ZStack {
            // Finder writes the names in black or white, depending on the Mac. Both are readable on this grey.
            Color(hex: 0x7A8791)
            Image(systemName: "arrow.right").font(.system(size: 38, weight: .semibold)).position(x: 300, y: 160)
            Text("Drag jpy to Applications and open it there. macOS refuses the first time.\nClick Done, then Open Anyway in System Settings, Privacy & Security.")
                .multilineTextAlignment(.center)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .position(x: 300, y: 325)
        }
        .foregroundStyle(.black)
        .frame(width: Self.size.width, height: Self.size.height)
    }
}
