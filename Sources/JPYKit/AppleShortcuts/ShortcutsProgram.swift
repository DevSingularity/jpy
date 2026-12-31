import Foundation

/// The program macOS has for its Shortcuts app. jpy hands a shortcut nothing: no input, no clipboard, no selection.
struct ShortcutsProgram: Sendable {
    enum Outcome: Equatable, Sendable {
        /// With what it answered, if that is a short text.
        case done(String?)
        case failed, stopped
    }

    var file = URL(filePath: "/usr/bin/shortcuts")
    var listLimit = Duration.seconds(10)
    /// How long one may take to stop by itself.
    var patience = 2.0

    /// nil when it could not be read.
    func list() async -> [AppleShortcut]? {
        let reading = Task { await run(["list", "--show-identifiers"], keeping: 1 << 18) }
        let limit = Task {
            try await Task.sleep(for: listLimit)
            reading.cancel()
        }
        defer { limit.cancel() }
        guard let (status, output) = await reading.value, status == 0, !reading.isCancelled else { return nil }
        return AppleShortcut.list(String(decoding: output, as: UTF8.self))
    }

    /// Cancelling the task stops it. There is no time limit, because some wait for an answer.
    func run(_ shortcut: AppleShortcut) async -> Outcome {
        guard AppleShortcut.isID(shortcut.id), let (status, output) = await run(["run", shortcut.id, "--output-path", "-"], keeping: 4096) else { return Task.isCancelled ? .stopped : .failed }
        if Task.isCancelled { return .stopped }
        return status == 0 ? .done(AppleShortcut.answer(output)) : .failed
    }

    /// nil when it did not start.
    private func run(_ arguments: [String], keeping limit: Int) async -> (status: Int32, output: Data)? {
        let run = ProgramRun(file: file, arguments: arguments, limit: limit)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { run.start($0) }
        } onCancel: { run.stop(patience: patience) }
    }
}

/// One start of a program. No thread waits for it: macOS says when there is something to read and when it is over.
private final class ProgramRun: @unchecked Sendable {
    /// Everything below is only touched here.
    private let queue = DispatchQueue(label: "dev.devsingularity.jpy.shortcuts", qos: .userInitiated)
    private let process = Process()
    private let pipe = Pipe()
    private let limit: Int
    private var output = Data()
    private var isStopped = false

    init(file: URL, arguments: [String], limit: Int) {
        self.limit = limit
        process.executableURL = file
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
    }

    func start(_ end: CheckedContinuation<(status: Int32, output: Data)?, Never>) {
        queue.async { [self] in
            let input = pipe.fileHandleForReading.fileDescriptor
            _ = fcntl(input, F_SETFL, O_NONBLOCK)
            let source = DispatchSource.makeReadSource(fileDescriptor: input, queue: queue)
            source.setEventHandler { [self] in if !read(input) { source.cancel() } }
            process.terminationHandler = { [self] process in
                process.terminationHandler = nil
                queue.async { [self] in
                    // What it printed last may not have been read yet.
                    _ = read(input)
                    source.cancel()
                    end.resume(returning: (process.terminationStatus, output))
                }
            }
            source.activate()
            do {
                if isStopped { throw CancellationError() }
                try process.run()
            } catch {
                source.cancel()
                end.resume(returning: nil)
            }
        }
    }

    /// The program listens for this, as for Control C in Terminal, and then ends the shortcut too.
    func stop(patience: Double) {
        queue.async { [self] in
            isStopped = true
            guard process.isRunning else { return }
            process.interrupt()
            queue.asyncAfter(deadline: .now() + patience) { [process] in if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        }
    }

    /// Reads all there is and keeps the beginning. False once there will be no more.
    private func read(_ input: Int32) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = Darwin.read(input, &buffer, buffer.count)
            guard count > 0 else { return count < 0 && errno == EAGAIN }
            output.append(contentsOf: buffer.prefix(min(count, limit - output.count)))
        }
    }
}
