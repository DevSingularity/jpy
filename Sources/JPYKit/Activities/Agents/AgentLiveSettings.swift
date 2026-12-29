import AppKit
import SwiftUI

/// Following live sessions, and the lines each tool needs for it.
struct AgentLiveSettings: View {
    @Bindable var model: AgentsModel

    var body: some View {
        let follows = model.options.followsSessions
        Section {
            Toggle("Follow live sessions", isOn: $model.options.followsSessions)
            if follows {
                if let problem = model.live.problem { Label(problem, systemImage: "exclamationmark.triangle") }
                Toggle("Open on live sessions", isOn: $model.options.opensOnSessions)
                Toggle("Show when one waits for you", isOn: $model.options.showsWaiting)
                Toggle(isOn: $model.options.announcesFinish) {
                    Text("Say when one is done")
                    Text("After more than a minute of work.")
                }
                Toggle("Play a sound with both", isOn: $model.options.playsSound)
            }
        } header: {
            Text("Live sessions")
        } footer: {
            SectionNote("See which session works, which is done and which waits for you. Your tools report this through their own hooks, over a private connection on this Mac. Needs Agents shown while closed to work in the background.")
        }
        if follows {
            Section {
                Picker("Answer in the notch", selection: $model.options.answerSeconds) {
                    ForEach(AgentsOptions.answerChoices, id: \.self) { seconds in
                        Text(seconds == 0 ? "Never" : "Within \(seconds) seconds").tag(seconds)
                    }
                }
                if model.options.answerSeconds > 0 {
                    Toggle(isOn: $model.options.leavesFrontTerminal) {
                        Text("Leave it to the terminal when it is in front")
                        Text("Then the question shows there without delay.")
                    }
                }
            } header: {
                Text("Permission")
            } footer: {
                SectionNote("The tool can hold its own question back while the notch offers an answer. After that time the terminal asks as usual. jpy allows one call at a time and never changes your rules.")
            }
        }
        ForEach(AgentTool.allCases, id: \.self) { tool in
            AgentHookSetup(tool: tool, helper: model.live.helper, isWanted: follows, isDemo: model.demo)
        }
    }
}

/// Shows precisely what goes into which file before anything is written.
private struct AgentHookSetup: View {
    let tool: AgentTool
    let helper: AgentHelper
    let isWanted: Bool
    /// Sample paths, and no file is read or written.
    let isDemo: Bool
    @State private var file: AgentHookFile?
    @State private var state: Result<AgentHooks.State, AgentHookFile.Problem> = .success(.absent)
    @State private var message: String?
    @State private var isCopied = false

    private var title: String { tool == .claude ? "Claude Code" : tool.title }
    private var isPresent: Bool { state != .success(.absent) && (try? state.get()) != nil }

    var body: some View {
        // The lines can still go out after following is turned off.
        Group {
            if isWanted || isPresent { section } else { EmptyView() }
        }
        .task(id: isWanted) { await load() }
    }

    private var section: some View {
        Section("\(title) hooks") {
            if let file {
                LabeledContent("File") { Text(verbatim: file.url.path).textSelection(.enabled) }
                switch state {
                case .success(.absent): Text("Not added yet.")
                case .success(.partial): Text("The lines are from another version of jpy.")
                case .success(.installed): Label("Added", systemImage: "checkmark")
                case .failure(let problem): Label(problem.text, systemImage: "exclamationmark.triangle")
                }
                if tool == .codex, isPresent { Text("Codex asks you to trust new hooks. Type /hooks in Codex once.") }
                DisclosureGroup(isPresent ? "The lines" : "What would be added") {
                    Text(verbatim: file.hooks.text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                HStack {
                    if isWanted, case .success(let state) = state, state != .installed {
                        Button(state == .partial ? "Update lines" : "Add to file") { change(adds: true) }
                    }
                    if isPresent { Button("Remove jpy’s lines") { change(adds: false) } }
                    if isWanted { Button(isCopied ? "Copied" : "Copy lines", action: copy) }
                }
                if let message { Text(message).textSelection(.enabled) }
                Text("Other hooks and settings stay as they are. jpy saves a copy of the file first.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func load() async {
        if isDemo {
            let home = URL(fileURLWithPath: "/Users/sample")
            let sample = AgentHelper(folder: home.appending(path: "Library/Application Support/jpy/agents"))
            file = AgentHookFile(url: AgentPaths.local(home: home, environment: [:]).hookFile(tool),
                                 hooks: AgentHooks(tool: tool, command: sample.command(for: tool), hearsInterrupts: true))
            return
        }
        let paths = AgentPaths.local(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
        let hearsInterrupts = tool == .claude && isWanted ? await ClaudeVersion.hearsInterrupts(in: paths.executableDirectories) : false
        file = AgentHookFile(url: paths.hookFile(tool), hooks: AgentHooks(tool: tool, command: helper.command(for: tool), hearsInterrupts: hearsInterrupts))
        refresh()
    }

    private func refresh() {
        guard let file else { return }
        state = Result { try file.state() }.mapError { $0 as? AgentHookFile.Problem ?? .unreadable }
    }

    private func change(adds: Bool) {
        guard !isDemo, let file else { return }
        do {
            if adds { try helper.install() }
            let backup = try adds ? file.add() : file.remove()
            message = backup.map { "Saved a copy as \($0.lastPathComponent). New sessions use the change." } ?? "New sessions use the change."
        } catch {
            message = (error as? AgentHookFile.Problem ?? .notWritten).text
        }
        refresh()
    }

    private func copy() {
        guard !isDemo, let file, (try? helper.install()) != nil else { return }
        NSPasteboard.general.clearContents()
        isCopied = NSPasteboard.general.setString(file.hooks.text, forType: .string)
    }
}

/// Claude Code opens with a warning when it finds an event it does not know, so newer events need a newer version.
enum ClaudeVersion {
    static let interrupts = [2, 1, 335]

    static func isRecent(_ output: String) -> Bool {
        guard let match = output.firstMatch(of: #/(\d+)\.(\d+)\.(\d+)/#),
              let major = Int(match.1), let minor = Int(match.2), let patch = Int(match.3) else { return false }
        return !([major, minor, patch].lexicographicallyPrecedes(interrupts))
    }

    static func hearsInterrupts(in folders: [URL]) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            guard let tool = folders.map({ $0.appending(path: "claude") }).first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else { return false }
            let process = Process(), pipe = Pipe()
            process.executableURL = tool
            process.arguments = ["--version"]
            process.environment = ProcessInfo.processInfo.environment.merging(["PATH": folders.map(\.path).joined(separator: ":")]) { $1 }
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return false }
            let limit = DispatchWorkItem { process.terminate() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: limit)
            let output = pipe.fileHandleForReading.readData(ofLength: 200)
            limit.cancel()
            return isRecent(String(decoding: output, as: UTF8.self))
        }.value
    }
}
