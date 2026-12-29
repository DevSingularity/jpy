import Foundation
import Observation

struct SystemSeries {
    static let capacity = 12

    var reading: SystemReading = .loading
    var ranking: SystemRanking = .loading
    var history: [Double?] = []

    mutating func append(_ reading: SystemReading) {
        self.reading = reading
        history.append(reading.graphValue)
        if history.count > Self.capacity { history.removeFirst() }
    }
}

@MainActor @Observable
final class SystemModel: ActivityModel {
    let preferences: Preferences
    var resource: SystemResource = .cpu {
        didSet {
            if resource != oldValue { updateNettop() }
        }
    }

    private var series: [SystemResource: SystemSeries] = [:]
    var current: SystemSeries { series[resource, default: SystemSeries()] }
    init(preferences: Preferences? = nil) { self.preferences = preferences ?? Preferences(defaults: nil) }

    var compact: CompactItem? { nil }

    @ObservationIgnored private let nettop = NettopSampler()
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var networkSampling: Task<Void, Never>?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isDemo = false

    func start() {}

    func setVisible(_ visible: Bool) {
        guard !isDemo, visible != isVisible else { return }
        isVisible = visible
        if visible {
            series = [:]
            sampling = Task { [weak self] in
                let clock = ContinuousClock()
                var previous: SystemSnapshot?
                while !Task.isCancelled {
                    let next = clock.now + .seconds(2)
                    let work = Task.detached(priority: .utility) { SystemSampler.capture() }
                    let snapshot = await withTaskCancellationHandler {
                        await work.value
                    } onCancel: {
                        work.cancel()
                    }
                    guard !Task.isCancelled, self != nil else { return }
                    self?.accept(snapshot, since: previous)
                    previous = snapshot
                    try? await clock.sleep(until: next)
                }
            }
        } else {
            sampling?.cancel()
            sampling = nil
        }
        updateNettop()
    }

    private func accept(_ snapshot: SystemSnapshot, since previous: SystemSnapshot?) {
        let gap = previous.map { snapshot.time.interval(since: $0.time) == nil } ?? false
        for resource in SystemResource.allCases {
            var resourceSeries = series[resource, default: SystemSeries()]
            if gap { resourceSeries.history.removeAll() }
            resourceSeries.append(snapshot.reading(for: resource, since: previous))
            if resource != .network {
                resourceSeries.ranking = snapshot.ranking(for: resource, since: previous)
            }
            series[resource] = resourceSeries
        }
    }

    private func updateNettop() {
        networkSampling?.cancel()
        networkSampling = nil
        guard !isDemo, isVisible, resource == .network else { return }
        series[.network, default: .init()].ranking = .loading
        networkSampling = Task { [weak self, nettop] in
            let clock = ContinuousClock()
            var previous: NettopSnapshot?
            while !Task.isCancelled {
                let next = clock.now + .seconds(2)
                let snapshot = await nettop.capture()
                guard !Task.isCancelled, self != nil else { return }
                self?.series[.network, default: .init()].ranking = snapshot?.ranking(since: previous) ?? .unavailable
                previous = snapshot
                try? await clock.sleep(until: next)
            }
        }
    }

    func loadDemo() {
        setVisible(false)
        isDemo = true
        resource = .cpu
        series = SystemDemo.series
    }
}
