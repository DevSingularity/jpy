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
    @FocusState private var isChoosingDay: Bool
    @FocusState private var isOnNote: Bool

    private var canMove: Bool { !isDone && model.canMove(item) }
    private var canFocus: Bool { !isDone && model.canFocus }
    private var isExpanded: Bool { model.expanded == item.id && item.note != nil }
    /// Half a page keeps the width for the title until somebody is on the row.
    private var showsNoteButton: Bool { item.note != nil && (isWide || isHovering || isExpanded || isOnNote || focus.wrappedValue?.id == item.id) }
    private var isLocked: Bool { isDone && !model.isTicked(item) && !item.canReopen }
    private var isOverdue: Bool { !isDone && model.isOverdue(item) }
    private var due: String? { item.due?.label(at: model.now, calendar: model.calendar) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row
            if isExpanded, let note = item.note {
                Text(EventNotes.linked(note))
                    .font(.islandBody).foregroundStyle(Theme.secondary).tint(Theme.blue).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 0, leading: 28, bottom: 6, trailing: 8))
            }
        }
        .background(isHovering || isExpanded ? Theme.raised : .clear, in: .rect(cornerRadius: 8, style: .continuous))
        .onHover { isHovering = $0 }
        .contextMenu {
            if canFocus { Button("Focus on this") { model.focus(on: item) } }
            if canMove { Section("Move to") { days } }
        }
    }

    private var row: some View {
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
            .accessibilityActions {
                if item.note != nil, !isWide { Button(noteLabel) { model.toggleNote(of: item) } }
                if canFocus { Button("Focus on this") { model.focus(on: item) } }
                if canMove { ForEach(model.days(for: item), id: \.date) { day in Button("Move to \(day.name)") { model.move(item, to: day.date) } } }
            }
            if showsNoteButton { noteButton }
            trailing
        }
        .padding(.trailing, 6)
        .frame(height: isWide ? 26 : 34)
    }

    private var noteButton: some View {
        Button { model.toggleNote(of: item) } label: {
            Image(systemName: "text.alignleft").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isExpanded ? ActivityID.tasks.tint : Theme.secondary).frame(width: 24, height: 24).contentShape(.rect)
        }
        .buttonStyle(TaskPressStyle(fill: .clear, shape: .rect(cornerRadius: 6, style: .continuous)))
        .focused($isOnNote)
        .help(isExpanded ? "Hide the note" : "Show the note")
        .accessibilityLabel(noteLabel)
    }

    private var noteLabel: String { "\(isExpanded ? "Hide" : "Show") the note of \(item.title)" }

    /// The service it comes from, until the pointer is on the row.
    @ViewBuilder
    private var trailing: some View {
        if canMove || showsSource {
            let showsDays = canMove && (isHovering || isChoosingDay)
            ZStack {
                if showsSource { SourceMark(source: item.source).frame(maxWidth: .infinity, alignment: .trailing).opacity(showsDays ? 0 : 1) }
                if canMove {
                    Menu { days } label: {
                        Image(systemName: "calendar").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.primary).frame(width: 24, height: 24).contentShape(.rect)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .focused($isChoosingDay)
                    .help("Move to another day")
                    .accessibilityLabel("Move \(item.title) to another day")
                    .opacity(showsDays ? 1 : 0)
                }
            }
            .frame(width: 24)
        }
    }

    private var days: some View {
        ForEach(model.days(for: item), id: \.date) { day in Button(day.name) { model.move(item, to: day.date) } }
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
        }
    }

    private var narrow: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                title
                HStack(spacing: 6) {
                    Text([due, item.code].compactMap { $0 }.joined(separator: "  ")).foregroundStyle(isOverdue ? Theme.red : Theme.secondary).lineLimit(1)
                    if item.note != nil, !showsNoteButton { Image(systemName: "text.alignleft").foregroundStyle(Theme.tertiary) }
                }
                .font(.islandCaption)
            }
            Spacer(minLength: 0)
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
