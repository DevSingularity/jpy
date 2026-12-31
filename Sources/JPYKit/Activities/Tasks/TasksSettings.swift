import SwiftUI

/// Sections for the settings window. Lives inside a grouped Form.
struct TasksSettings: View {
    let model: TasksModel
    @Bindable var preferences: Preferences

    private var options: Binding<TasksOptions> { $preferences.values.tasksOptions }

    var body: some View {
        if model.connected.isEmpty { connect } else { lists }
        Section("Order") {
            Picker("Group by", selection: options.grouping) {
                Text("Time").tag(TasksOptions.Grouping.time)
                Text("List").tag(TasksOptions.Grouping.list)
            }
            Picker("Sort by", selection: options.order) {
                Text("Due time").tag(TasksOptions.Order.due)
                Text("Priority").tag(TasksOptions.Order.priority)
            }
        }
        Section {
            Picker("Add new tasks to", selection: options.destination) {
                Text("Automatic").tag(String?.none)
                ForEach(model.connected) { source in
                    let places = model.destinations.filter { $0.source == source }
                    if !places.isEmpty {
                        Section(source.title) { ForEach(places) { Text($0.title).tag(Optional($0.id)) } }
                    }
                }
            }
            Picker("What shows while closed", selection: options.closed) {
                Text("How many are left").tag(TasksOptions.Closed.left)
                Text("The next one due").tag(TasksOptions.Closed.next)
            }
        } footer: {
            SectionNote("The next task's name also shows when you share your screen. Without a time, you see the number.")
        }
        MoreSettings {
            Section {
                Picker("Due, unless you type a date", selection: options.defaultDue) {
                    Text("Today").tag(TasksOptions.DefaultDue.today)
                    Text("Tomorrow").tag(TasksOptions.DefaultDue.tomorrow)
                    Text("No date").tag(TasksOptions.DefaultDue.none)
                }
                Toggle("Overdue first", isOn: options.overdueFirst)
                Toggle("Show what you finished today", isOn: options.showsDone)
            } footer: {
                SectionNote("Click the calendar in Tasks for the next 7 days and tasks without a date.")
            }
        }
    }

    private var connect: some View {
        Section {
            LabeledContent("Nothing connected yet") {
                HStack {
                    if model.canAskForReminders { Button("Use Reminders") { Task { await model.requestAccess() } } }
                    if let open = model.openConnections { Button("Connections", action: open) }
                }
            }
        } header: { Text("Lists") } footer: { SectionNote("Tasks come from \(ActivityID.tasks.connectors.map(\.title).spokenList(.and)).") }
    }

    private var lists: some View {
        ForEach(model.connected) { source in
            let places = model.places.filter { $0.source == source }
            Section(source.title) {
                if let problem = model.problems.first(where: { $0.id == source }) {
                    LabeledContent(problem.text) { Button("Try again") { model.retry(source) }.disabled(!problem.canRetry) }
                } else if places.isEmpty {
                    Text(model.loading.contains(source) ? "Loading lists" : "No lists yet").foregroundStyle(.secondary)
                }
                ForEach(places) { Toggle($0.title, isOn: isShown($0)) }
            }
        }
    }

    private func isShown(_ place: TaskPlace) -> Binding<Bool> {
        Binding {
            !preferences.values.tasksOptions.hiddenPlaces.contains(place.id)
        } set: { shown in
            if shown { preferences.values.tasksOptions.hiddenPlaces.remove(place.id) } else { preferences.values.tasksOptions.hiddenPlaces.insert(place.id) }
        }
    }
}
