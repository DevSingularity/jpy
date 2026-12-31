import Foundation

/// A second jpy that makes one file smaller and is gone. A damaged file can end it or keep it forever, and neither reaches the notch.
@MainActor
final class ShelfSmallerProcess {
    private let process = Process()
    private let input = Pipe()

    nonisolated private static let option = "--make-smaller"
    nonisolated static let prefix = "jpy-smaller-"

    /// A folder of its own for one file, so whatever is left in it can go.
    nonisolated static func folder(in parent: URL) -> URL { parent.appending(path: prefix + UUID().uuidString, directoryHint: .isDirectory) }

    // MARK: The app

    /// nil when it is done. `patience` is how long it may show no sign of life. A sleeping Mac does not count.
    func run(_ purpose: ShelfSmaller.Purpose, from source: URL, in folder: URL, helper: URL, patience: Duration, onPercent: @escaping @MainActor (Int) -> Void) async -> ShelfSmaller.Trouble? {
        let output = Pipe(), (signs, sign) = AsyncStream.makeStream(of: Int.self)
        process.executableURL = helper
        process.arguments = [Self.option, purpose.rawValue, source.path, folder.path]
        // Low Power Mode slows the whole Mac down. This also leaves the fast cores alone.
        process.qualityOfService = ProcessInfo.processInfo.isLowPowerModeEnabled ? .background : .utility
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, FileHandle.nullDevice)
        process.terminationHandler = { _ in sign.finish() }
        output.fileHandleForReading.readabilityHandler = { handle in
            // One byte for each step, so nothing arrives in halves.
            if let percent = handle.availableData.last { sign.yield(Int(min(percent, 100))) } else { handle.readabilityHandler = nil }
        }
        guard (try? process.run()) != nil else { return .failed }
        var watchdog = stop(after: patience)
        for await percent in signs {
            watchdog.cancel()
            watchdog = stop(after: patience)
            onPercent(percent)
        }
        watchdog.cancel()
        guard process.terminationReason == .exit else { return .failed }
        return process.terminationStatus == 0 ? nil : ShelfSmaller.Trouble(rawValue: process.terminationStatus) ?? .failed
    }

    /// Without its input it tidies up and leaves, also when jpy is gone a moment later. SIGKILL for one that is stuck and does neither.
    func stop() {
        try? input.fileHandleForWriting.close()
        Task {
            try? await Task.sleep(for: .seconds(1))
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func stop(after patience: Duration) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: patience, clock: .suspending)
            if !Task.isCancelled { stop() }
        }
    }

    // MARK: The second jpy

    /// Ends the process when it was started for this.
    nonisolated static func answer(_ arguments: [String]) {
        guard arguments.first == option else { return }
        guard arguments.count == 4, let purpose = ShelfSmaller.Purpose(rawValue: arguments[1]) else { exit(ShelfSmaller.Trouble.failed.rawValue) }
        let folder = URL(filePath: arguments[3], directoryHint: .isDirectory)
        // It is deleted below, so it has to be one of ours.
        guard folder.lastPathComponent.hasPrefix(prefix) else { exit(ShelfSmaller.Trouble.failed.rawValue) }
        signal(SIGPIPE, SIG_IGN)
        // The input ends with jpy, however that ends, and then nobody waits for this file.
        Thread.detachNewThread {
            _ = try? FileHandle.standardInput.readToEnd()
            try? FileManager.default.removeItem(at: folder)
            exit(ShelfSmaller.Trouble.failed.rawValue)
        }
        Task.detached(priority: .utility) {
            var last = -1.0
            do {
                try await ShelfSmaller.make(purpose, from: URL(filePath: arguments[2]), in: folder) { share in
                    guard share.isFinite, share - last >= 0.001 else { return }
                    last = share
                    var percent = UInt8(min(max(share, 0), 1) * 100)
                    write(STDOUT_FILENO, &percent, 1)
                }
                exit(0)
            } catch { exit((error as? ShelfSmaller.Trouble ?? .failed).rawValue) }
        }
        dispatchMain()
    }
}
