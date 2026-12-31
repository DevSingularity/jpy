import SwiftUI

struct TasksView: View {
    let model: TasksModel
    let state: NotchState
    let size: ActivitySize
    @State private var isHolding = false

    var body: some View {
        Tile {
            switch model.phase {
            case .unconnected: TasksConnectNotice(model: model, askForAccess: askForAccess)
            case .loading: Notice(symbol: ActivityID.tasks.symbol, title: "Loading tasks")
            case .failed: TasksFailedNotice(model: model)
            case .ready where size == .full: FullTasks(model: model, askForAccess: askForAccess)
            case .ready: HalfTasks(model: model, askForAccess: askForAccess)
            }
        }
        // A menu hangs outside the panel, which would close as the pointer follows it.
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in hold(true) }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in hold(false) }
        .onDisappear { hold(false) }
    }

    private func hold(_ on: Bool) {
        guard on != isHolding else { return }
        isHolding = on
        state.holds += on ? 1 : -1
    }

    /// The system prompt sits outside the panel too.
    private func askForAccess() {
        let state = state
        state.holds += 1
        Task {
            await model.requestAccess()
            state.holds -= 1
        }
    }
}

private struct TasksConnectNotice: View {
    let model: TasksModel
    let askForAccess: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Notice(symbol: ActivityID.tasks.symbol, title: title, message: message).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if model.canAskForReminders {
                    Button("Use Reminders", action: askForAccess).buttonStyle(IslandButtonStyle(kind: .filled))
                } else if model.access != .restricted {
                    Button("Allow Reminders", action: TaskLinks.openPrivacySettings).buttonStyle(IslandButtonStyle(kind: .filled))
                }
                if let open = model.openConnections {
                    Button("Connections", action: open).buttonStyle(IslandButtonStyle())
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var title: String {
        if model.canAskForReminders { return "See today's tasks here" }
        return model.access == .restricted ? "Reminders is restricted on this Mac" : "Reminders access is off"
    }

    private var message: String {
        let place = model.openConnections == nil ? "in Settings, Connections" : "in Connections"
        let others = ActivityID.tasks.connectors.filter { $0.tasks != nil }.map(\.title).spokenList(.or)
        return model.canAskForReminders ? "Start with Reminders, or connect\n\(others) \(place)." : "You can also connect\n\(others) \(place)."
    }
}

private struct TasksFailedNotice: View {
    let model: TasksModel

    var body: some View {
        let problems = model.problems
        Notice(symbol: "exclamationmark.triangle.fill", title: "Could not load your tasks",
               message: reasons(problems),
               actionTitle: problems.contains(where: \.canRetry) ? "Try again" : nil,
               action: { problems.filter(\.canRetry).forEach { model.retry($0.id) } })
    }

    /// One full reason and the other names, so it fits a half tile.
    private func reasons(_ problems: [TasksModel.Problem]) -> String {
        let others = problems.dropFirst().map(\.id.title)
        return (problems.prefix(1).map(\.text) + (others.isEmpty ? [] : ["\(others.formatted(.list(type: .and))) failed too."])).joined(separator: "\n")
    }
}

// MARK: Layouts

private struct FullTasks: View {
    let model: TasksModel
    let askForAccess: () -> Void

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    TaskCount(model: model)
                    TaskSummary(model: model).padding(.top, 5)
                    Spacer(minLength: 0)
                    AheadButton(model: model).padding(.top, 1)
                }
                Spacer(minLength: 0)
                TaskEntry(model: model, askForAccess: askForAccess)
            }
            .frame(width: 212, alignment: .leading)
            .focusSection()
            TaskListPane(model: model, isWide: true).focusSection()
        }
    }
}

private struct HalfTasks: View {
    let model: TasksModel
    let askForAccess: () -> Void
    private var isAdding: Bool { model.isAdding }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                TaskCount(model: model)
                TaskSummary(model: model)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    AddButton(isOpen: isAdding) { model.isAdding.toggle() }
                    if !isAdding { AheadButton(model: model) }
                }
            }
            .frame(width: 66, alignment: .leading)
            .focusSection()
            if isAdding {
                VStack(alignment: .leading, spacing: 4) {
                    Text("New task").font(.islandTitle)
                    if let note = model.note {
                        MessageLine(text: note.text, isFailure: note.isFailure).padding(.leading, -6)
                    } else {
                        Text("Type a date too, such as\ntomorrow at 5pm.").font(.islandCaption).foregroundStyle(Theme.secondary)
                    }
                    Spacer(minLength: 0)
                    TaskEntry(model: model, takesFocus: true, askForAccess: askForAccess)
                }
            } else {
                TaskListPane(model: model, isWide: false).focusSection()
            }
        }
        .onAppear { model.isAdding = !model.entryText.isEmpty }
        .onDisappear { model.isAdding = false }
    }
}

private struct AddButton: View {
    let isOpen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: isOpen ? "xmark" : "plus")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isHovering ? Theme.primary : Theme.secondary)
                .frame(width: 30, height: 30)
                .contentShape(.circle)
        }
        .buttonStyle(TaskPressStyle(fill: isHovering ? Theme.raisedHover : Theme.raised, shape: .circle))
        .onHover { isHovering = $0 }
        .help(isOpen ? "Back to the list" : "Add a task")
        .accessibilityLabel(isOpen ? "Back to the list" : "Add a task")
    }
}

/// The switch between today and what is ahead.
private struct AheadButton: View {
    let model: TasksModel
    @State private var isHovering = false

    var body: some View {
        let isOn = model.looksAhead
        Button { model.lookAhead(!isOn) } label: {
            Image(systemName: "calendar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Color.black : isHovering ? Theme.primary : Theme.secondary)
                .frame(width: 30, height: 30)
                .contentShape(.circle)
        }
        .buttonStyle(TaskPressStyle(fill: isOn ? ActivityID.tasks.tint : isHovering ? Theme.raisedHover : Theme.raised, shape: .circle))
        .onHover { isHovering = $0 }
        .help(isOn ? "Back to today" : "Next 7 days and no date")
        .accessibilityLabel("Next 7 days and no date")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct TaskCount: View {
    let model: TasksModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let count = model.looksAhead ? model.aheadCount : model.openItems.count
        Text("\(count)")
            .font(.islandHero)
            .opticalMargin("\(count)")
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .contentTransition(.numericText(countsDown: true))
            .animation(reduceMotion ? nil : Theme.content, value: count)
            .frame(height: 40)
            .accessibilityLabel("\(count) \(count == 1 ? "task" : "tasks") \(model.looksAhead ? "ahead" : "left today")")
    }
}

private struct TaskSummary: View {
    let model: TasksModel

    var body: some View {
        let overdue = model.looksAhead ? 0 : model.openItems.filter(model.isOverdue).count
        VStack(alignment: .leading, spacing: 1) {
            if model.looksAhead { title("ahead").frame(height: 24).accessibilityHidden(true) } else if model.sweeps.isEmpty { title("left today").accessibilityHidden(true) } else { sweeps }
            if overdue > 0 { Text("\(overdue) overdue").font(.islandBody).foregroundStyle(Theme.red) }
            if !model.looksAhead, model.options.showsDone, !model.doneItems.isEmpty { Text("\(model.doneItems.count) done").font(.islandBody).foregroundStyle(Theme.secondary) }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func title(_ text: String) -> some View { Text(text).font(.islandTitle).foregroundStyle(ActivityID.tasks.tint) }

    private var sweeps: some View {
        Menu {
            ForEach(model.sweeps, id: \.name) { sweep in Button(sweep.name) { model.move(sweep.items, to: sweep.day) } }
        } label: {
            HStack(spacing: 3) {
                title("left today")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.secondary).accessibilityHidden(true)
            }
            .frame(height: 24)
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Move several tasks to another day")
        .accessibilityLabel("Move several tasks to another day")
    }
}
