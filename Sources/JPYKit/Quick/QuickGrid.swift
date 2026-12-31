import SwiftUI

/// Every component in a few quiet rows. The arrow keys move in it.
struct QuickGrid: View {
    /// The page before typing never scrolls, so all of them have to fit in three rows.
    static let columns = 7

    let items: [QuickItem]
    let selectedID: String?
    let run: (QuickItem) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: Self.columns), spacing: 4) {
            ForEach(items) { item in
                if let activity = item.component {
                    Cell(activity: activity, place: item.detail ?? "", isSelected: item.id == selectedID) { run(item) }
                }
            }
        }
    }

    private struct Cell: View {
        let activity: ActivityID
        let place: String
        let isSelected: Bool
        let action: () -> Void
        @State private var hovering = false

        var body: some View {
            Button(action: action) {
                VStack(spacing: 5) {
                    Image(systemName: activity.symbol)
                        .symbolRenderingMode(.monochrome)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? activity.tint : hovering ? Theme.primary : Theme.secondary)
                        .frame(height: 18)
                    Text(activity.title).font(.islandCaption).foregroundStyle(isSelected || hovering ? Theme.primary : Theme.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 53)
                .background(isSelected ? Theme.raisedHover : hovering ? Theme.raised : .clear, in: .rect(cornerRadius: 10, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { hovering = $0 }
            .accessibilityLabel("Open \(activity.title), \(place)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

/// One press of an arrow key in a grid that has rows under it, or in rows alone.
enum QuickMove {
    case up, down, left, right

    /// `grid` items come first, then rows up to `count`.
    func target(from index: Int, grid: Int, count: Int, columns: Int = QuickGrid.columns) -> Int {
        guard index < grid else {
            switch self {
            case .left, .right: return index
            case .down: return (index + 1) % count
            case .up: return index > grid ? index - 1 : grid > 0 ? (grid - 1) / columns * columns : count - 1
            }
        }
        switch self {
        case .left: return (index + grid - 1) % grid
        case .right: return (index + 1) % grid
        case .up: return index >= columns ? index - columns : count - 1
        case .down:
            if index + columns < grid { return index + columns }
            // A short last row is still a row to stop in.
            if index / columns < (grid - 1) / columns { return grid - 1 }
            return grid < count ? grid : index % columns
        }
    }
}
