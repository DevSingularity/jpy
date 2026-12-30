import SwiftUI

/// The rewrite beside the original. Nothing changes until it is used.
struct RewritePane: View {
    let model: PrompterModel
    let isFull: Bool

    var body: some View {
        switch model.rewrite.phase {
        case .idle: Color.clear.onAppear { model.pane = .editing }
        case .working(let part, let count):
            VStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(model.rewrite.job?.kind.title ?? "").font(.islandTitle)
                Text(count > 1 ? "Part \(part) of \(count), on this Mac." : "Working on this Mac.").font(.islandCaption).foregroundStyle(Theme.secondary)
                Button("Cancel", action: model.discardRewrite).buttonStyle(IslandButtonStyle())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.secondary)
                Text("Could not rewrite this").font(.islandTitle)
                Text("\(message) Your script is unchanged.").font(.islandCaption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                HStack(spacing: 6) {
                    Button("Back", action: model.discardRewrite).buttonStyle(IslandButtonStyle())
                    Button("Try again", action: model.rewrite.retry).buttonStyle(IslandButtonStyle(kind: .filled))
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .ready(let new):
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: isFull ? 16 : 12) {
                    column("Original", model.text, Theme.secondary)
                    column(model.rewrite.job?.kind.title ?? "New", new, Theme.primary)
                }
                HStack(spacing: 6) {
                    if isFull { Text("Written on this Mac. Read it before you use it.").font(.islandCaption).foregroundStyle(Theme.secondary) }
                    Spacer(minLength: 0)
                    Button("Discard", action: model.discardRewrite).buttonStyle(IslandButtonStyle())
                    Button("Use", action: model.useRewrite).buttonStyle(IslandButtonStyle(kind: .filled))
                }
            }
        }
    }

    private func column(_ title: String, _ text: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).foregroundStyle(Theme.primary)
                Spacer(minLength: 0)
                Text(isFull ? "\(ScriptText.words(in: text).count.formatted()) words" : ScriptText.words(in: text).count.formatted()).foregroundStyle(Theme.secondary)
            }
            .font(.islandCaption)
            .lineLimit(1)
            ScrollView {
                Text(text).font(isFull ? .islandBody : .islandCaption).foregroundStyle(tint).lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    // Lets the last line scroll clear of the fade.
                    .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)
            .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14) } }
        }
        .frame(maxWidth: .infinity)
    }
}
