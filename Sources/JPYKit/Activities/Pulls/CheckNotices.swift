/// Speaks once about checks that were seen running and are now done.
struct CheckNotices {
    private var running: Set<PullRequest.ID> = []

    var isWaiting: Bool { !running.isEmpty }

    mutating func next(_ pulls: [PullRequest]) -> HUDEvent? {
        let done = pulls.filter { running.contains($0.id) && ($0.checks == .passing || $0.checks == .failing) }
        running = Set(pulls.lazy.filter { $0.checks == .running }.map(\.id))
        guard let first = done.first else { return nil }
        let failed = done.filter { $0.checks == .failing }, count = failed.isEmpty ? done.count : failed.count
        let word = failed.isEmpty ? "passed" : "failed"
        return HUDEvent(kind: .limit, symbol: failed.isEmpty ? "checkmark.circle.fill" : "xmark.circle.fill", tint: failed.isEmpty ? Theme.green : Theme.red,
                        text: done.count == 1 ? "Checks \(word)" : "\(count) \(word)", leading: done.count == 1 ? "#\(first.number)" : "Checks")
    }
}
