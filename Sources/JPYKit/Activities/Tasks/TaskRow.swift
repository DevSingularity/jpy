import SwiftUI

struct TaskFocus: Hashable {
    enum Part { case check, title }
    var id: TaskItem.ID
    var part: Part
}

struct TaskRow: View {
    let model: TasksModel
    let item: TaskItem
    let isDone: Bool
    /// Off under a heading that already says it.
    let showsSource: Bool
    let isWide: Bool
    let focus: FocusState<TaskFocus?>.Binding
    @State private var isHovering = false

    private var isLocked: Bool { isDone && !model.isTicked(item) && !item.canReopen }
    private var isOverdue: Bool { !isDone && model.isOverdue(item) }
    private var due: String? { item.due?.label(at: model.now, calendar: model.calendar) }

    var body: some View {
        HStack(spacing: 2) {
            CheckButton(isDone: isDone, isRaised: item.priority.isRaised, title: item.title) { model.toggle(item) }
                .disabled(isLocked)
                .focused(focus, equals: TaskFocus(id: item.id, part: .check))
            Button { TaskLinks.open(item) } label: {
                Group { if isWide { wide } else { narrow } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .opacity(isDone ? 0.5 : 1)
            }
            .buttonStyle(TaskPressStyle(fill: .clear, shape: .rect(cornerRadius: 6, style: .continuous)))
            .focused(focus, equals: TaskFocus(id: item.id, part: .title))
            .help([item.title, item.code].compactMap { $0 }.joined(separator: "  "))
            .accessibilityLabel(spoken)
            .accessibilityHint("Opens in \(item.source.title)")
        }
        .padding(.trailing, 6)
        .frame(height: isWide ? 26 : 34)
        .background(isHovering ? Theme.raised : .clear, in: .rect(cornerRadius: 8, style: .continuous))
        .onHover { isHovering = $0 }
    }

    private var wide: some View {
        HStack(spacing: 8) {
            // The title matters more, so a code that does not fit is left out.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title.fixedSize()
                    if let code = item.code { Text(code).font(.islandCaption).foregroundStyle(Theme.tertiary).fixedSize() }
                }
                title
            }
            Spacer(minLength: 4)
            if let due { Text(due).font(.islandCaption).foregroundStyle(isOverdue ? Theme.red : Theme.secondary).fixedSize() }
            if showsSource { SourceMark(source: item.source) }
        }
    }

    private var narrow: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                title
                Text([due, item.code].compactMap { $0 }.joined(separator: "  "))
                    .font(.islandCaption).foregroundStyle(isOverdue ? Theme.red : Theme.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if showsSource { SourceMark(source: item.source) }
        }
    }

    private var title: some View {
        Text(item.title).font(.islandTitle).foregroundStyle(Theme.primary).strikethrough(isDone).lineLimit(1)
    }

    private var spoken: String {
        [item.title, item.code, item.priority.isRaised ? "high priority" : nil, isOverdue ? "overdue" : nil, due, item.source.title]
            .compactMap { $0 }.joined(separator: ", ")
    }
}

struct SourceMark: View {
    let source: ConnectorID

    var body: some View {
        Image(systemName: source.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.tertiary)
            .frame(width: 16)
            .help(source.title)
            .accessibilityHidden(true)
    }
}

/// Fills at once, then the tick draws itself.
private struct CheckButton: View {
    let isDone: Bool
    let isRaised: Bool
    let title: String
    let action: () -> Void
    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Circle()
                .strokeBorder(isHovering ? ActivityID.tasks.tint : (isRaised ? Theme.primary : Theme.tertiary), lineWidth: isRaised ? 2 : 1.5)
                .overlay { if isDone { Circle().fill(Theme.lit(ActivityID.tasks.tint)) } }
                .overlay {
                    Tick().trim(from: 0, to: isDone ? 1 : (isHovering ? 1 : 0))
                        .stroke(isDone ? Color.black : ActivityID.tasks.tint, style: .init(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .padding(4.5)
                        .animation(reduceMotion ? nil : Theme.content, value: isDone)
                }
                .frame(width: 16, height: 16)
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(TaskPressStyle(fill: .clear, shape: .circle))
        .onHover { isHovering = $0 }
        .help(isDone ? "Undo" : "Complete")
        .accessibilityLabel(isDone ? "Undo \(title)" : "Complete \(title)")
    }
}

private struct Tick: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.05))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY - rect.height * 0.12))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.14))
        return path
    }
}
