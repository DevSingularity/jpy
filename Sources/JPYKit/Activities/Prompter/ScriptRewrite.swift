import Foundation
import Observation

/// One rewrite at a time, always waiting for a decision before it touches the script.
@MainActor @Observable
final class ScriptRewrite {
    enum Phase: Equatable {
        case idle
        case working(part: Int, of: Int)
        case ready(String)
        case failed(String)
    }

    private(set) var phase = Phase.idle
    private(set) var job: RewriteJob?

    @ObservationIgnored private let writer: any ScriptWriter
    @ObservationIgnored private var task: Task<Void, Never>?

    init(writer: any ScriptWriter) { self.writer = writer }

    var isAvailable: Bool { writer.isAvailable }

    func start(_ job: RewriteJob) {
        task?.cancel()
        self.job = job
        let parts = job.parts
        guard !parts.isEmpty else { return clear() }
        phase = .working(part: 1, of: parts.count)
        task = Task { [weak self, writer] in
            do {
                var results: [String] = []
                for (index, part) in parts.enumerated() {
                    if index > 0 { self?.phase = .working(part: index + 1, of: parts.count) }
                    results.append(try await writer.rewrite(part, following: job.instructions(for: part)))
                    guard !Task.isCancelled else { return }
                }
                self?.phase = .ready(results.joined(separator: "\n"))
            } catch {
                if !Task.isCancelled { self?.phase = .failed(error.localizedDescription) }
            }
        }
    }

    func retry() { if let job { start(job) } }

    func clear() {
        task?.cancel()
        phase = .idle
        job = nil
    }
}
