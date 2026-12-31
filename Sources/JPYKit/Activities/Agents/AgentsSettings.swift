import SwiftUI

struct AgentsSettings: View {
    let model: AgentsModel

    var body: some View {
        @Bindable var model = model
        Section("Tools") {
            ForEach(AgentTool.allCases, id: \.self) { tool in
                Toggle(tool == .claude ? "Claude Code" : tool.title, isOn: shown(tool))
                    .disabled(model.options.orderedTools == [tool])
            }
            if model.options.orderedTools.count > 1 {
                Picker("First tool", selection: firstTool) {
                    ForEach(model.options.orderedTools, id: \.self) { tool in
                        Text(tool.title).tag(tool)
                    }
                }
            }
        }
        AgentFolders(options: $model.options, remove: model.removeAccount)
        ClaudeLimitSettings(options: model.options)
        Section {
            Picker("What shows while closed", selection: $model.options.compact) {
                ForEach(AgentsOptions.Compact.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if let item = model.compact {
                LabeledContent("Now", value: [item.leading, item.text].compactMap { $0 }.joined(separator: " · "))
            }
        } footer: {
            SectionNote("Limit left is for the five hours you are in, of the first tool. Tool and limit shows the one that is working.")
        }
        Section {
            Toggle(isOn: $model.options.warnsAboutLimits) {
                Text("Warn about limits")
                Text("When one may run out early, when a week ends mostly unused, and when a used up one is back. Once each.")
            }
            Toggle(isOn: $model.options.saysWhenDone) {
                Text("Say when a session is done")
                Text("Once, when it goes silent with an answer after a minute of work.")
            }
        } footer: {
            SectionNote("Both need Agents open or shown while closed, the first with a limit.")
        }
        AgentLiveSettings(model: model)
        MoreSettings {
            Section {
                Picker("Show first", selection: $model.options.hero) {
                    ForEach(AgentsOptions.Hero.allCases, id: \.self) { hero in
                        Text(hero.title).tag(hero)
                    }
                }
                Picker("Chart", selection: $model.options.chart) {
                    ForEach(AgentsOptions.Chart.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .disabled(!model.options.showsProject)
                Toggle("Mark an even pace", isOn: $model.options.showsPace)
                Toggle("Show project names", isOn: $model.options.showsProject)
                Picker("Turn limits orange at", selection: $model.options.lowLimitPercent) {
                    ForEach([0, 5, 10, 15, 20, 25, 30], id: \.self) { percent in
                        Text(percent == 0 ? "Never" : "\(percent)% left").tag(percent)
                    }
                }
            } footer: {
                SectionNote("jpy only reads logs on this Mac. Tokens leave out cache reads. A quiet session may be done, wait for you or run a long command.")
            }
        }
    }

    private func shown(_ tool: AgentTool) -> Binding<Bool> {
        Binding(get: { model.options.orderedTools.contains(tool) }, set: { model.options.setShown(tool, $0) })
    }

    private var firstTool: Binding<AgentTool> {
        Binding(get: { model.options.orderedTools[0] }, set: { model.options.moveFirst($0) })
    }
}
