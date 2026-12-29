import SwiftUI

/// The list, or the calm state when it is empty, with what needs saying below it.
struct TaskListPane: View {
    let model: TasksModel
    let isWide: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let items = model.items
        VStack(spacing: 4) {
            if items.isEmpty {
                AllDone(hasProblems: !model.problems.isEmpty)
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: isWide ? 0 : 2) {
                        ForEach(items) { TaskRow(model: model, item: $0, isWide: isWide).transition(.opacity) }
                    }
                    .padding(.bottom, isWide ? 0 : 12)
                }
                .scrollIndicators(.never)
                .mask { fade(isOn: !isWide && items.count > 3) }
            }
            TaskMessages(model: model, isWide: isWide)
        }
        .animation(reduceMotion ? nil : Theme.content, value: items.map(\.id))
    }

    /// Rows are cut at the edge here, so the last one trails off instead.
    private func fade(isOn: Bool) -> some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .black.opacity(isOn ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 18)
        }
    }
}

private struct AllDone: View {
    let hasProblems: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Color.black, ActivityID.tasks.tint)
                .accessibilityHidden(true)
            Text(hasProblems ? "Nothing else due" : "All done").font(.islandTitle)
            if !hasProblems { Text("The rest of today is yours.").font(.islandCaption).foregroundStyle(Theme.secondary) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct TaskMessages: View {
    let model: TasksModel
    let isWide: Bool

    var body: some View {
        if let note = model.note {
            MessageLine(text: note.text, isFailure: note.isFailure)
        } else if model.canUndo {
            MessageLine(text: "Completed") { MessageButton(title: "Undo", action: model.undoLast) }
        }
        ForEach(model.problems) { problem in
            MessageLine(text: problem.text, isFailure: true) {
                if problem.canRetry {
                    MessageButton(title: "Retry", symbol: isWide ? nil : "arrow.clockwise") { model.retry(problem.id) }
                }
            }
        }
    }
}

struct MessageLine<Action: View>: View {
    let text: String
    var isFailure = false
    @ViewBuilder var action: Action

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isFailure ? "exclamationmark.triangle.fill" : "checkmark").font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isFailure ? Theme.red : ActivityID.tasks.tint).accessibilityHidden(true)
            Text(text).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true).help(text)
            Spacer(minLength: 4)
            action
        }
        .frame(minHeight: 24)
        .padding(.leading, 6)
    }
}

extension MessageLine where Action == EmptyView {
    init(text: String, isFailure: Bool = false) {
        self.init(text: text, isFailure: isFailure) { EmptyView() }
    }
}

private struct MessageButton: View {
    let title: String
    /// Replaces the title where space is short.
    var symbol: String?
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 11, weight: .bold)).frame(width: 24)
                } else {
                    Text(title).font(.islandBody).padding(.horizontal, 10)
                }
            }
            .frame(height: 24)
            .contentShape(.capsule)
        }
        .buttonStyle(TaskPressStyle(fill: isHovering ? Theme.raisedHover : Theme.raised, shape: .capsule))
        .onHover { isHovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Answers a press within a frame. Keyboard focus keeps the system ring.
struct TaskPressStyle<Outline: Shape>: ButtonStyle {
    var fill: Color
    var shape: Outline

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Theme.track.opacity(1.4) : fill, in: shape)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .contentShape(.focusEffect, shape)
    }
}
