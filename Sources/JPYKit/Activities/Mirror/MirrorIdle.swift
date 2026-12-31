import SwiftUI

/// Off, but already in the chosen shape and light, so the options show before the camera is on.
struct MirrorIdle: View {
    let options: MirrorOptions
    var asksFirst = false
    let start: () -> Void

    var body: some View {
        switch options.shape {
        case .tile, .whole:
            Tile(padding: 0) {
                notice
                    .background { if options.hasLight { inner.fill(Theme.ink) } }
                    .padding(options.hasLight ? MirrorFrame<EmptyView, EmptyView>.lightWidth : 0)
                    .background { if options.hasLight { Rectangle().fill(Theme.primary) } }
            }
        case .circle:
            Tile {
                HStack(spacing: 16) {
                    Circle()
                        .fill(Theme.raised)
                        .overlay {
                            Image(systemName: "web.camera.fill").font(.islandValue).foregroundStyle(Theme.secondary)
                        }
                        .overlay { if options.hasLight { Circle().strokeBorder(Theme.primary, lineWidth: 10) } }
                        .frame(width: 116, height: 116)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("See yourself before a call").font(.islandTitle)
                        Text(message).font(.islandCaption).foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Start", action: start).buttonStyle(IslandButtonStyle(kind: .filled)).padding(.top, 2)
                    }
                    .frame(maxWidth: 170, alignment: .leading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var message: String { asksFirst ? "Shows your camera. macOS asks once." : "The camera stays off until you start it." }
    private var inner: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

    private var notice: some View {
        Notice(symbol: "web.camera.fill", title: "See yourself before a call", message: message, actionTitle: "Start", action: start)
    }
}
