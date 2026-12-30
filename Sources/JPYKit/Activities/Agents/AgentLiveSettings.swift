import AppKit
import SwiftUI

/// Following live sessions, and the lines each tool needs for it.
struct AgentLiveSettings: View {
    @Bindable var model: AgentsModel

    var body: some View {
        let follows = model.options.followsSessions
        Section {
            Toggle("Follow sessions live", isOn: $model.options.followsSessions)
            if follows {
                if let problem = model.live.problem { Label(problem, systemImage: "exclamationmark.triangle") }
                Toggle("Show when one waits for you", isOn: $model.options.showsWaiting)
                Toggle("Play a sound when one waits", isOn: $model.options.playsSound)
                    .disabled(!model.options.showsWaiting)
            }
        } header: {
            Text("Live sessions")
        } footer: {
            SectionNote("Recent then also shows which session waits for you, and a click goes to its terminal. Your tools report this through their own hooks, over a private connection on this Mac. jpy only watches: you answer in the terminal. Needs Agents open or shown while closed.")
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
    @State private var isBusy = false

    private var title: String { tool == .claude ? "Claude Code" : tool.title }
    private var isPresent: Bool { state != .success(.absent) && (try? state.get()) != nil }

    var body: some View {
        // The lines can still go out after following is turned off.
        Group {
            if isWanted || isPresent { section } else { EmptyView() }
        }
        .task(id: isWanted) { await load() }
        .onChange(of: isWanted) { _, wanted in
            guard !wanted, !isDemo else { return }
            let helper = helper
            Task.detached { Self.cleanUp(helper) }
        }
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
                .disabled(isBusy)
                if let message { Text(message).textSelection(.enabled) }
                Text("Other hooks and settings stay as they are. jpy saves a copy of the file first. The lines run a small script of jpy with your tool, so remove them here before you delete jpy.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
    }

    private nonisolated static func files(_ helper: AgentHelper, hearsInterrupts: Bool) -> [AgentTool: AgentHookFile] {
        let paths = AgentPaths.local(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment)
        return Dictionary(uniqueKeysWithValues: AgentTool.allCases.map { tool in
            (tool, AgentHookFile(url: paths.hookFile(tool), hooks: AgentHooks(tool: tool, command: helper.command(for: tool), hearsInterrupts: hearsInterrupts)))
        })
    }

    /// Only once following is off, because the running app needs its folder.
    private nonisolated static func cleanUp(_ helper: AgentHelper) {
        helper.removeIfUnused(by: Array(files(helper, hearsInterrupts: false).values))
    }

    private func load() async {
        if isDemo {
            let home = URL(fileURLWithPath: "/Users/sample")
            let sample = AgentHelper(folder: home.appending(path: "Library/Application Support/jpy/agents"))
            file = AgentHookFile(url: AgentPaths.local(home: home, environment: [:]).hookFile(tool),
                                 hooks: AgentHooks(tool: tool, command: sample.command(for: tool), hearsInterrupts: true))
            return
        }
        let folders = AgentPaths.local(home: FileManager.default.homeDirectoryForCurrentUser, environment: ProcessInfo.processInfo.environment).executableDirectories
        let hearsInterrupts = tool == .claude && isWanted ? await ClaudeVersion.hearsInterrupts(in: folders) : false
        file = Self.files(helper, hearsInterrupts: hearsInterrupts)[tool]
        await work { _ in nil }
    }

    /// Reading and changing the file stays off the main thread. Says what happened, if anything did.
    private func work(_ change: @escaping @Sendable (AgentHookFile) throws -> String?) async {
        guard let file else { return }
        isBusy = true
        let result = await Task.detached(priority: .userInitiated) {
            let said: String?
            do { said = try change(file) } catch { said = (error as? AgentHookFile.Problem ?? .notWritten).text }
            let state = Result { try file.state() }.mapError { $0 as? AgentHookFile.Problem ?? .unreadable }
            return (said, state)
        }.value
        if let said = result.0 { message = said }
        state = result.1
        isBusy = false
    }

    private func change(adds: Bool) {
        guard !isDemo, !isBusy else { return }
        let helper = helper, isWanted = isWanted
        Task {
            await work { file in
                if adds { try helper.install() }
                let copy = try adds ? file.add() : file.remove()
                let kept = copy.map { " A copy of the file as it was is \($0.lastPathComponent)." } ?? ""
                if adds { return "New sessions use the lines.\(kept)" }
                let rest = try file.mentionsScript() ? " Another line still runs jpy’s hook.pl. Somebody changed it, so jpy leaves it to you." : ""
                if !isWanted { Self.cleanUp(helper) }
                return "jpy’s lines are gone.\(kept)\(rest)"
            }
        }
    }

    private func copy() {
        guard !isDemo, let file, (try? helper.install()) != nil else { return }
        isCopied = Clipboard.write { $0.setString(file.hooks.text, forType: .string) }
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
