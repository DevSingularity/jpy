import Foundation
import Observation
import SwiftUI

struct SystemSeries {
    static let window = 24
    static let capacity = window / SystemRefresh.responsive.seconds

    var reading: SystemReading = .loading
    var ranking: SystemRanking = .loading
    var history: [Double?] = []
    var incompleteApps = false

    var isWaitingForFirstReading: Bool {
        switch reading {
        case .loading, .waitingForBaseline: history.allSatisfy { $0 == nil }
        default: false
        }
    }

    mutating func append(_ reading: SystemReading, capacity: Int = Self.capacity) {
        self.reading = reading
        history.append(reading.graphValue)
        if history.count > capacity { history.removeFirst(history.count - capacity) }
    }
}

@MainActor @Observable
final class SystemModel: ActivityModel {
    let preferences: Preferences
    var options: SystemOptions { preferences.values.systemOptions }
    var resource: SystemResource {
        get { selection.flatMap { options.readings.contains($0) ? $0 : nil } ?? options.first }
        set {
            guard newValue != resource, options.readings.contains(newValue) else { return }
            selection = newValue
            updateNettop()
        }
    }

    private var selection: SystemResource?
    private var series: [SystemResource: SystemSeries] = [:]
    private var compactReadings: [SystemResource: SystemReading] = [:]
    var current: SystemSeries {
        var current = series[resource, default: SystemSeries()]
        if isDemo {
            let step = options.refresh.seconds / SystemRefresh.responsive.seconds
            let samples = current.history.reversed().enumerated().filter { $0.offset.isMultiple(of: step) }
            current.history = Array(samples.map(\.element).reversed())
        }
        return current
    }

    init(preferences: Preferences? = nil) { self.preferences = preferences ?? Preferences(defaults: nil) }

    var compact: CompactItem? {
        guard preferences.values.showsWhileClosed(.system) else { return nil }
        let right = options.right
        let left = options.left
        guard let primary = compactReading(right), primary.displayValue != nil else {
            return left.flatMap { resource in
                compactReading(resource).flatMap { compactItem(resource, reading: $0) }
            }
        }
        var leading: String?
        var leadingSpoken: String?
        if let left, let secondary = compactReading(left), let value = secondary.displayValue {
            leading = compactText(left, value: value, named: true)
            leadingSpoken = compactSpoken(left, reading: secondary, value: value)
        }
        return compactItem(right, reading: primary, leading: leading, leadingSpoken: leadingSpoken)
    }

    private func compactReading(_ resource: SystemResource) -> SystemReading? {
        if isDemo || isVisible, let current = series[resource]?.reading, current.displayValue != nil { return current }
        return compactReadings[resource]
    }

    private func compactItem(_ resource: SystemResource, reading: SystemReading, leading: String? = nil,
                             leadingSpoken: String? = nil) -> CompactItem? {
        guard let value = reading.displayValue else { return nil }
        let spoken = [leadingSpoken, compactSpoken(resource, reading: reading, value: value)]
            .compactMap { $0 }.joined(separator: ", ")
        return CompactItem(activity: .system, symbol: resource.symbol,
                           tint: options.warns(for: resource, reading: reading) ? Theme.orange : ActivityID.system.tint,
                           text: compactText(resource, value: value, named: leading != nil), leading: leading, spoken: spoken)
    }

    private func compactSpoken(_ resource: SystemResource, reading: SystemReading, value: Double) -> String {
        let warning = options.warns(for: resource, reading: reading) ? ", above warning level" : ""
        return "\(resource.title) \(options.value(for: resource, amount: value).label)\(warning)"
    }

    private func compactText(_ resource: SystemResource, value: Double, named: Bool) -> String {
        let reading = options.value(for: resource, amount: value).label
        guard named else { return reading }
        let name: String
        switch resource {
        case .cpu: name = "CPU"
        case .memory: name = "Mem"
        case .energy: name = "Power"
        case .disk: name = "Disk"
        case .network: name = "Net"
        }
        return "\(name) \(reading)"
    }

    @ObservationIgnored private let nettop = NettopSampler()
    @ObservationIgnored private var sampling: Task<Void, Never>?
    @ObservationIgnored private var networkSampling: Task<Void, Never>?
    @ObservationIgnored private(set) var plan: SystemSamplingPlan?
    @ObservationIgnored private var networkPace: Int?
    @ObservationIgnored private var lastClosedSample: ContinuousClock.Instant?
    @ObservationIgnored private var preferredStart: SystemResource?
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var isDemo = false
    @ObservationIgnored private var isRunning = false
    @ObservationIgnored private var observationID = 0

    func start() {
        guard !isRunning, !isDemo else { return }
        isRunning = true
        watchPreferences()
    }

    func stop() {
        isRunning = false
        isVisible = false
        observationID += 1
        updateSampling()
        compactReadings = [:]
    }

    func setVisible(_ visible: Bool) {
        guard !isDemo, visible != isVisible else { return }
        isVisible = visible
        if visible {
            selection = nil
            series = [:]
            start()
        }
        updateSampling()
    }

    private func watchPreferences() {
        let id = observationID
        let first = withObservationTracking { options.first } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.isRunning, id == self.observationID else { return }
                self.watchPreferences()
            }
        }
        if preferredStart != first { selection = nil }
        preferredStart = first
        updateSampling()
    }

    private func updateSampling() {
        let wanted = isRunning ? SystemSamplingPlan.make(options: options, visible: isVisible,
                                                         whileClosed: preferences.values.showsWhileClosed(.system)) : nil
        if wanted != plan {
            sampling?.cancel()
            sampling = nil
            if let wanted, wanted.expanded && wanted.seconds != plan?.seconds {
                series = [:]
            }
            plan = wanted
            if let wanted { sample(wanted) }
        }
        if !preferences.values.showsWhileClosed(.system) { compactReadings = [:] }
        updateNettop()
    }

    private func sample(_ plan: SystemSamplingPlan) {
        sampling = Task { [weak self] in
            let clock = ContinuousClock()
            let cadence = Duration.seconds(plan.seconds)
            if !plan.expanded, let previousRun = self?.lastClosedSample {
                try? await clock.sleep(until: previousRun + cadence)
            }
            var previous: SystemSnapshot?
            while !Task.isCancelled {
                let now = clock.now
                if !plan.expanded {
                    guard self?.preferences.values.showsWhileClosed(.system) == true else { return }
                    self?.lastClosedSample = now
                }
                let work = Task.detached(priority: .utility) { () -> SystemSnapshot? in
                    guard !Task.isCancelled else { return nil }
                    return SystemSampler.capture(resources: plan.resources, expanded: plan.expanded,
                                                 includeApps: plan.includeApps && plan.resources.contains { $0 != .network })
                }
                let snapshot = await withTaskCancellationHandler {
                    await work.value
                } onCancel: {
                    work.cancel()
                }
                guard !Task.isCancelled, let snapshot, self != nil else { return }
                self?.accept(snapshot, since: previous, plan: plan)
                previous = snapshot
                if !plan.expanded { self?.lastClosedSample = clock.now }
                try? await clock.sleep(until: (plan.expanded ? now : clock.now) + cadence)
            }
        }
    }

    private func accept(_ snapshot: SystemSnapshot, since previous: SystemSnapshot?, plan: SystemSamplingPlan) {
        let gap = previous.map { snapshot.time.interval(since: $0.time, maximum: plan.maximumInterval) == nil } ?? false
        let showsCompact = preferences.values.showsWhileClosed(.system)
        if !plan.expanded && !showsCompact { return }
        for resource in plan.resources {
            let reading = snapshot.reading(for: resource, since: previous, maximumInterval: plan.maximumInterval)
            if showsCompact && (resource == options.right || resource == options.left) {
                switch reading {
                case .waitingForBaseline where previous == nil: break
                default: compactReadings[resource] = reading
                }
            }
            if plan.expanded {
                var resourceSeries = series[resource, default: SystemSeries()]
                if gap { resourceSeries.history.removeAll() }
                resourceSeries.append(reading, capacity: SystemSeries.window / plan.seconds)
                if resource != .network && plan.includeApps {
                    resourceSeries.ranking = snapshot.ranking(for: resource, since: previous,
                                                              maximumInterval: plan.maximumInterval)
                    resourceSeries.incompleteApps = snapshot.incompleteApps || previous?.incompleteApps == true
                }
                series[resource] = resourceSeries
            }
        }
    }

    private func updateNettop() {
        let wanted = isRunning && isVisible && options.topApps > 0 && resource == .network ? options.refresh.seconds : nil
        guard wanted != networkPace else { return }
        networkSampling?.cancel()
        networkSampling = nil
        networkPace = wanted
        guard let wanted else { return }
        series[.network, default: .init()].ranking = .loading
        series[.network, default: .init()].incompleteApps = false
        networkSampling = Task { [weak self, nettop] in
            let clock = ContinuousClock()
            var previous: NettopSnapshot?
            while !Task.isCancelled {
                let next = clock.now + .seconds(wanted)
                let snapshot = await nettop.capture()
                guard !Task.isCancelled, self != nil else { return }
                self?.series[.network, default: .init()].ranking =
                    snapshot?.ranking(since: previous, maximumInterval: Double(wanted * 2) + 0.5) ?? .unavailable
                self?.series[.network, default: .init()].incompleteApps =
                    snapshot?.incompleteApps == true || previous?.incompleteApps == true
                previous = snapshot
                try? await clock.sleep(until: next)
            }
        }
    }

    func loadDemo() {
        stop()
        isDemo = true
        selection = nil
        series = SystemDemo.series
    }
}
