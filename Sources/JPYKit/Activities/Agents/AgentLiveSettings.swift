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
                if let problem = model.live.problem { Caution(problem) }
                Toggle("Show when one waits for you", isOn: $model.options.showsWaiting)
                Toggle("Play a sound when one waits", isOn: $model.options.playsSound)
                    .disabled(!model.options.showsWaiting)
            }
        } header: {
            Text("Live sessions")
        } footer: {
            SectionNote("Recent then also shows which session waits for you, and a click goes to its terminal. Your tools report this through their own hooks, over a private connection on this Mac. jpy only watches: you answer in the terminal. Needs Agents open or shown while closed.")
        }
        // Named apart from the rows of the folders above, which a form would mix up with these.
        ForEach(AgentTool.allCases.flatMap(model.options.sources(of:)), id: \.settingsID) { source in
            let isOnly = model.options.sources(of: source.tool).count == 1
            AgentHookSetup(source: source, title: isOnly ? source.tool.fullTitle : model.options.title(of: source), helper: model.live.helper,
                           accounts: model.options.accounts, isWanted: follows, isDemo: model.demo)
        }
    }
}

private extension AgentSource {
    var settingsID: String { "\(tool.rawValue) \(folder ?? "")" }
}

private extension AgentTool {
    var fullTitle: String { self == .claude ? "Claude Code" : title }
}

/// Shows precisely what goes into which file before anything is written.
private struct AgentHookSetup: View {
    let source: AgentSource
    let title: String
    let helper: AgentHelper
    let accounts: [AgentAccount]
    let isWanted: Bool
    /// Sample paths, and no file is read or written.
    let isDemo: Bool
    @State private var file: AgentHookFile?
    @State private var state: Result<AgentHooks.State, AgentHookFile.Problem> = .success(.absent)
    @State private var message: String?
    @State private var isCopied = false
    @State private var isBusy = false

    private var tool: AgentTool { source.tool }
    private var isPresent: Bool { state != .success(.absent) && (try? state.get()) != nil }

    var body: some View {
        // The lines can still go out after following is turned off.
        Group {
            if isWanted || isPresent { section } else { EmptyView() }
        }
        .task(id: isWanted) { await load() }
        .onChange(of: isWanted) { _, wanted in
            guard !wanted, !isDemo else { return }
            let helper = helper, accounts = accounts
            Task.detached { Self.cleanUp(helper, accounts) }
        }
    }

    private var section: some View {
        Section("\(title) hooks") {
            if let file {
                LabeledContent("File") { Text(verbatim: file.url.path).textSelection(.enabled) }
                switch state {
                case .success(.absent): Text("Not added yet.")
                case .success(.partial): Text(isWanted ? "The lines are from another version of jpy." : "jpy’s lines are still in the file.")
                case .success(.installed): Label("Added", systemImage: "checkmark")
                case .failure(let problem): Caution(problem.text)
                }
                if tool == .codex, isPresent { Text("Codex asks you to trust new hooks. Type /hooks in Codex once.") }
                DisclosureGroup(isPresent ? "The lines" : "What would be added") {
                    Text(verbatim: file.hooks.text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                }
                HStack {
                    if isWanted, case .success(let state) = state, state != .installed {
                        Button(state == .partial ? "Update the lines of \(title)" : "Add to \(title)") { change(adds: true) }
                    }
                    if isPresent { Button("Remove from \(title)") { change(adds: false) } }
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

    /// Only once following is off, because the running app needs its folder.
    private nonisolated static func cleanUp(_ helper: AgentHelper, _ accounts: [AgentAccount]) {
        helper.removeIfUnused(by: helper.files(with: accounts))
    }

    private func load() async {
        if isDemo {
            let home = URL(fileURLWithPath: "/Users/sample")
            let sample = AgentHelper(folder: home.appending(path: "Library/Application Support/jpy/agents"))
            file = sample.file(of: source, in: .local(home: home, environment: [:]), hearsInterrupts: true)
            return
        }
        let paths = AgentPaths.standard
        let hearsInterrupts = tool == .claude && isWanted ? await ClaudeVersion.hearsInterrupts(in: paths.executableDirectories) : false
        file = helper.file(of: source, in: paths, hearsInterrupts: hearsInterrupts)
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
        let helper = helper, accounts = accounts, isWanted = isWanted
        Task {
            await work { file in
                if adds { try helper.install() }
                let copy = try adds ? file.add() : file.remove()
                let kept = copy.map { " A copy of the file as it was is \($0.lastPathComponent)." } ?? ""
                if adds {
                    let start = file.hooks.tool == .claude ? "Claude Code uses the lines from now on, also in open sessions." : "New sessions use the lines once you trust them."
                    return start + kept
                }
                let rest = try file.mentionsScript() ? " Another line still runs jpy’s hook.pl. Somebody changed it, so jpy leaves it to you." : ""
                if !isWanted { Self.cleanUp(helper, accounts) }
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
            // Not a request to end, because a tool that hangs may ignore one.
            let limit = DispatchWorkItem { kill(process.processIdentifier, SIGKILL) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: limit)
            let output = pipe.fileHandleForReading.readData(ofLength: 200)
            limit.cancel()
            return isRecent(String(decoding: output, as: UTF8.self))
        }.value
    }
}
