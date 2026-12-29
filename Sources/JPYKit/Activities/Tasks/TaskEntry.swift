import SwiftUI

/// One field, with the date it understood and where the task will go.
struct TaskEntry: View {
    let model: TasksModel
    var takesFocus = false
    let askForAccess: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "calendar").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                Text(model.draftDate).contentTransition(.identity)
                Spacer(minLength: 4)
                destinationMenu
            }
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            HStack(spacing: 4) {
                TextField("Add a task", text: $model.entryText, prompt: Text("Add a task").foregroundStyle(Theme.tertiary))
                    .textFieldStyle(.plain)
                    .font(.islandBody)
                    .focused($isFocused)
                    .focusEffectDisabled()
                    .onSubmit(submit)
                    .help("Dates work too, such as \"tomorrow at 5pm\"")
                Button(action: submit) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(model.canAdd ? Color.black : Theme.tertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(.circle)
                }
                .buttonStyle(TaskPressStyle(fill: model.canAdd ? ActivityID.tasks.tint : .clear, shape: .circle))
                .disabled(!model.canAdd)
                .accessibilityLabel("Add task")
            }
            .padding(.leading, 12)
            .padding(.trailing, 5)
            .frame(height: 32)
            .background(isFocused ? Theme.raisedHover : Theme.raised, in: .capsule(style: .circular))
            .overlay { Capsule(style: .circular).strokeBorder(isFocused ? Theme.tertiary : .clear, lineWidth: 1) }
            .contentShape(.capsule)
            .onTapGesture { isFocused = true }
        }
        .onAppear { if takesFocus { isFocused = true } }
    }

    /// Focus stays, so several tasks can go in one after another.
    private func submit() {
        model.add()
        isFocused = true
    }

    private var destinationMenu: some View {
        Menu {
            ForEach(model.destinations) { destination in
                Toggle(destination.title, isOn: .init(get: { destination == model.destination }, set: { _ in model.destinationID = destination.id }))
            }
            if model.access == .notAsked, !model.requestFailed {
                Divider()
                Button("Use Reminders…", action: askForAccess)
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.destination.map { $0.team?.name ?? $0.source.title } ?? "No list").lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
            }
            .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Where new tasks go")
        .accessibilityLabel("Add to \(model.destination?.title ?? "no list")")
    }
}
