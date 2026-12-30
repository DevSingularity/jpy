import Darwin
import Foundation
import os

struct NettopRow: Equatable, Sendable {
    let process: String
    let bytes: SystemBytes
}

func parseNettop(_ output: String) -> [Int32: NettopRow]? {
    let lines = output.split(whereSeparator: \.isNewline)
    guard let header = lines.first.map(csvFields),
          let received = header.firstIndex(of: "bytes_in"),
          let sent = header.firstIndex(of: "bytes_out") else { return nil }
    var results: [Int32: NettopRow] = [:]
    for line in lines.dropFirst() {
        let fields = csvFields(line)
        guard fields.count > max(received, sent), let process = fields.first,
              let separator = process.lastIndex(of: "."),
              let pid = Int32(process[process.index(after: separator)...]), pid > 0,
              let input = UInt64(fields[received]), let output = UInt64(fields[sent]) else { continue }
        results[pid] = NettopRow(process: String(process[..<separator]), bytes: SystemBytes(input: input, output: output))
    }
    return results
}

private func csvFields(_ line: Substring) -> [String] {
    var fields: [String] = []
    var field = ""
    var quoted = false
    var characters = line.makeIterator()
    var character = characters.next()
    while let current = character {
        character = characters.next()
        switch current {
        case "\"" where quoted && character == "\"":
            field.append("\"")
            character = characters.next()
        case "\"":
            quoted.toggle()
        case "," where !quoted:
            fields.append(field)
            field = ""
        default:
            field.append(current)
        }
    }
    fields.append(field)
    return fields
}

struct NettopProcess: Equatable, Sendable {
    let row: NettopRow
    let app: String
    let start: UInt64
}

struct NettopSnapshot: Sendable {
    let time: SystemSampleTime
    let processes: [Int32: NettopProcess]
    var incompleteApps = false

    func ranking(since previous: Self?, maximumInterval: Double = 4.5) -> SystemRanking {
        guard let previous, let seconds = time.interval(since: previous.time, maximum: maximumInterval) else { return .loading }
        return SystemRanking.group(processes.compactMap { pid, process in
            guard let baseline = previous.processes[pid], baseline.start == process.start,
                  baseline.app == process.app, baseline.row.process == process.row.process,
                  let rate = process.row.bytes.rate(since: baseline.row.bytes, seconds: seconds) else { return nil }
            return (process.app, rate.total)
        })
    }
}

actor NettopSampler {
    private var running = false

    func capture() async -> NettopSnapshot? {
        guard !running, !Task.isCancelled else { return nil }
        running = true
        defer { running = false }
        let command = NettopCommand()
        let work = Task.detached(priority: .utility) { command.capture() }
        return await withTaskCancellationHandler {
            await work.value
        } onCancel: {
            work.cancel()
            command.cancel()
        }
    }
}

private final class NettopCommand: Sendable {
    private struct State {
        var cancelled = false
        var process: Process?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func cancel() {
        state.withLock {
            $0.cancelled = true
            if let process = $0.process, process.isRunning { process.terminate() }
        }
    }

    func capture() -> NettopSnapshot? {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let launched = state.withLock { state in
            guard !state.cancelled, !Task.isCancelled else { return false }
            do {
                try process.run()
                state.process = process
                return true
            } catch {
                return false
            }
        }
        guard launched else { return nil }
        let deadline = DispatchWorkItem { self.cancel() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3, execute: deadline)
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        guard process.terminationStatus == 0, !Task.isCancelled, !state.withLock({ $0.cancelled }),
              let text = String(data: output, encoding: .utf8), let rows = parseNettop(text) else { return nil }

        let time = SystemSampler.now()
        var processes: [Int32: NettopProcess] = [:]
        var incomplete = false
        for (pid, row) in rows {
            if Task.isCancelled { return nil }
            var info = proc_bsdinfo()
            let size = Int32(MemoryLayout.size(ofValue: info))
            guard let app = SystemSampler.appPath(pid: pid) else { continue }
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else {
                if errno == EPERM || errno == EACCES { incomplete = true }
                continue
            }
            let start = info.pbi_start_tvsec * 1_000_000 + info.pbi_start_tvusec
            processes[pid] = NettopProcess(row: row, app: app, start: start)
        }
        return NettopSnapshot(time: time, processes: processes, incompleteApps: incomplete)
    }
}
