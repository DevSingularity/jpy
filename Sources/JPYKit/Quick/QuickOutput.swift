import SwiftUI

/// Everything a script printed. The arrows scroll it.
struct QuickOutput: View {
    let item: QuickItem
    /// The line at the top.
    let line: Int
    let output: ScriptOutput?

    var body: some View {
        Tile {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    QuickIcon(item: item, size: 20)
                    Text(item.title).font(.islandTitle).lineLimit(1)
                    Spacer(minLength: 8)
                    if let output, !output.status.succeeded || output.truncated {
                        Text(output.status.succeeded ? "Only the beginning" : output.status.title).font(.islandCaption).foregroundStyle(output.status.succeeded ? Theme.secondary : Theme.orange)
                    }
                }
                if let output {
                    if output.text.isEmpty {
                        Text("It printed nothing.").font(.islandBody).foregroundStyle(Theme.secondary)
                    } else { text(output) }
                } else {
                    Text("Running").font(.islandBody).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func text(_ output: ScriptOutput) -> some View {
        let lines = output.text.components(separatedBy: "\n")
        return ScrollViewReader { proxy in
            FadingScroll {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(lines.indices, id: \.self) { place in
                        Text(lines[place].isEmpty ? " " : lines[place]).font(.system(size: 12, design: .monospaced)).fontDesign(.monospaced).foregroundStyle(Theme.primary).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: line) { _, line in proxy.scrollTo(min(line, lines.count - 1), anchor: .top) }
        }
    }
}
