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
        ClaudeLimitSettings()
        Section("Tile") {
            Picker("Lead with", selection: $model.options.hero) {
                ForEach(AgentsOptions.Hero.allCases, id: \.self) { hero in
                    Text(hero.title).tag(hero)
                }
            }
            Toggle("Show even pace mark", isOn: $model.options.showsPace)
            Toggle("Show project names", isOn: $model.options.showsProject)
            Picker("Turn limits orange at", selection: $model.options.lowLimitPercent) {
                ForEach([0, 5, 10, 15, 20, 25, 30], id: \.self) { percent in
                    Text(percent == 0 ? "Never" : "\(percent)% left").tag(percent)
                }
            }
        }
        Section {
            Toggle("Warn about limits", isOn: $model.options.warnsAboutLimits)
        } footer: {
            SectionNote("Once per window: when a limit is likely to run out early, or a week is about to reset mostly unused. Needs Agents open, or shown while closed with a limit.")
        }
        Section {
            Toggle("Say when a session is done", isOn: $model.options.saysWhenDone)
        } footer: {
            SectionNote("Once, when a session goes silent with its final answer after more than a minute of work. Needs Agents open or shown while closed.")
        }
        AgentLiveSettings(model: model)
        Section {
            Picker("Show", selection: $model.options.compact) {
                ForEach(AgentsOptions.Compact.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            if let item = model.compact {
                LabeledContent("Current display") {
                    Text([item.leading, item.text].compactMap { $0 }.joined(separator: " · "))
                }
            }
        } header: {
            Text("Closed display")
        } footer: {
            SectionNote("Limit left uses the first available 5-hour reading. Tool and limit follows the working tool when one is active. Working sessions counts those whose log is still growing.")
        }
        Section("Codex limits") {
            Text("Use Codex CLI to generate a local limit reading. Each window is shown until its reset time.")
        }
        Section("Privacy") {
            Text("jpy reads local usage, limits, and activity metadata. The Claude Code setup saves only limit percentages and reset times.")
            Text("Recent sessions come from the same local logs, which are only read. A log can’t tell a question from a long command, so jpy only says how long a session has been quiet.")
            Text("Following sessions live adds which one waits, from the tools’ own hooks. jpy keeps the project folder in memory and drops prompts, replies and commands at once.")
            Text("Usage counts input, output, and cache writes, excluding cache reads.")
        }
    }

    private func shown(_ tool: AgentTool) -> Binding<Bool> {
        Binding(get: { model.options.orderedTools.contains(tool) }, set: { model.options.setShown(tool, $0) })
    }

    private var firstTool: Binding<AgentTool> {
        Binding(get: { model.options.orderedTools[0] }, set: { model.options.moveFirst($0) })
    }
}
