enum SystemRefresh: Int, CaseIterable, Codable {
    case responsive = 2
    case balanced = 4
    case relaxed = 6

    var seconds: Int { rawValue }
}

enum SystemNetworkUnit: String, CaseIterable, Codable {
    case bytes, bits

    var title: String {
        switch self {
        case .bytes: "Bytes"
        case .bits: "Bits"
        }
    }
}

struct SystemOptions: Codable, Equatable {
    var order = SystemResource.allCases
    var hidden: [SystemResource] = []
    var opensTo = SystemResource.cpu
    var closedRight = SystemResource.cpu
    var closedLeft: SystemResource?
    var refresh = SystemRefresh.responsive
    var networkUnit = SystemNetworkUnit.bytes
    var warnings: [String: Double] = [:]
    var appCount = 3

    var ordered: [SystemResource] {
        var seen: Set<SystemResource> = []
        return (order + SystemResource.allCases).filter { seen.insert($0).inserted }
    }

    var readings: [SystemResource] {
        let enabled = ordered.filter { !hidden.contains($0) }
        return enabled.isEmpty ? [.cpu] : enabled
    }

    var first: SystemResource { readings.contains(opensTo) ? opensTo : readings[0] }
    var right: SystemResource { readings.contains(closedRight) ? closedRight : first }
    var left: SystemResource? {
        closedLeft.flatMap { $0 != right && readings.contains($0) ? $0 : nil }
    }
    var topApps: Int { min(max(appCount, 0), 3) }

    mutating func setShown(_ resource: SystemResource, _ isShown: Bool) {
        if isShown {
            hidden.removeAll { $0 == resource }
        } else if readings.count > 1 && !hidden.contains(resource) {
            hidden.append(resource)
        }
        opensTo = first
        closedRight = right
        closedLeft = left
    }

    mutating func move(_ resource: SystemResource, by offset: Int) {
        var items = ordered
        guard let start = items.firstIndex(of: resource), items.indices.contains(start + offset) else { return }
        items.swapAt(start, start + offset)
        order = items
    }

    func warns(for resource: SystemResource, reading: SystemReading) -> Bool {
        guard let threshold = warnings[resource.rawValue], threshold.isFinite, threshold > 0,
              let value = reading.graphValue else { return false }
        return value > threshold
    }

    func value(for resource: SystemResource, amount: Double) -> SystemValueText {
        if resource == .network && networkUnit == .bits {
            return .bitsPerSecond(amount * 8)
        }
        return resource.appValue(amount)
    }

    func thresholdScale(for resource: SystemResource) -> (unit: String, divisor: Double, defaultValue: Double) {
        switch resource {
        case .cpu, .memory: ("%", 0.01, 80)
        case .energy: ("W", 1, 20)
        case .disk: ("MB/s", 1e6, 100)
        case .network:
            networkUnit == .bits ? ("Mb/s", 125_000, 80) : ("MB/s", 1e6, 10)
        }
    }
}

struct SystemSamplingPlan: Equatable, Sendable {
    let resources: Set<SystemResource>
    let seconds: Int
    let expanded: Bool
    let includeApps: Bool

    static func make(options: SystemOptions, visible: Bool, whileClosed: Bool, savesPower: Bool = false) -> Self? {
        if visible {
            return Self(resources: Set(options.readings), seconds: options.refresh.seconds,
                        expanded: true, includeApps: options.topApps > 0)
        }
        guard whileClosed else { return nil }
        let resources = Set([options.right, options.left].compactMap { $0 })
        return Self(resources: resources, seconds: max(savesPower ? 15 : 5, options.refresh.seconds),
                    expanded: false, includeApps: false)
    }

    /// Between the first two looks after opening. Much less and the processor's own counters are too coarse.
    static let firstPause = Duration.milliseconds(400)

    /// A reading that took longer than the time between two would start the next one at once, again and again.
    static func nextLook(planned: ContinuousClock.Instant, now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        max(planned, now + firstPause)
    }

    var maximumInterval: Double { Double(seconds * 2) + 0.5 }
}
