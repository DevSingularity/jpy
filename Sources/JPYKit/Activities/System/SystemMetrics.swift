import Foundation

enum SystemResource: String, CaseIterable, Codable, Identifiable, Sendable {
    case cpu, memory, energy, disk, network

    var id: Self { self }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .energy: "Energy"
        case .disk: "Disk"
        case .network: "Network"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .energy: "bolt.fill"
        case .disk: "internaldrive"
        case .network: "network"
        }
    }
}

struct SystemSampleTime: Sendable {
    let continuous: Double
    let awake: Double

    func interval(since previous: Self, maximum: Double = 4.5) -> Double? {
        let elapsed = continuous - previous.continuous
        let awakeElapsed = awake - previous.awake
        guard elapsed > 0, elapsed <= maximum, awakeElapsed > 0,
              abs(elapsed - awakeElapsed) < 0.25 else { return nil }
        return elapsed
    }
}

struct CPUTicks: Sendable {
    let user: UInt64
    let nice: UInt64
    let system: UInt64
    let idle: UInt64

    func delta(since previous: Self) -> Self? {
        guard let user = systemDelta(user, previous.user),
              let nice = systemDelta(nice, previous.nice),
              let system = systemDelta(system, previous.system),
              let idle = systemDelta(idle, previous.idle) else { return nil }
        return Self(user: user, nice: nice, system: system, idle: idle)
    }

    static func load(current: [Self], previous: [Self]) -> CPULoad? {
        guard !current.isEmpty, current.count == previous.count else { return nil }
        var user = 0.0
        var system = 0.0
        var idle = 0.0
        for (current, previous) in zip(current, previous) {
            guard let ticks = current.delta(since: previous) else { return nil }
            user += Double(ticks.user) + Double(ticks.nice)
            system += Double(ticks.system)
            idle += Double(ticks.idle)
        }
        let total = user + system + idle
        guard total > 0 else { return nil }
        return CPULoad(user: user / total, system: system / total, idle: idle / total)
    }
}

struct CPULoad: Sendable {
    let user: Double
    let system: Double
    let idle: Double
    var total: Double { user + system }
}

struct SystemMemory: Sendable {
    let app: UInt64
    let wired: UInt64
    let compressed: UInt64
    let total: UInt64
    let pressure: Int32?

    var used: Double { Double(app) + Double(wired) + Double(compressed) }

    var pressureLabel: String {
        switch pressure {
        case 1: "Pressure normal"
        case 2: "Pressure high"
        case 4: "Pressure critical"
        default: "Pressure unknown"
        }
    }
}

enum BatteryPower: Equatable, Sendable {
    case measured(draw: Double, isCharging: Bool)
    case noBattery
    case unavailable

    static func measured(millivolts: Int64, milliamps: Int64) -> Self {
        // IORegistry can encode a negative current as an unsigned 32-bit value.
        let current = ((Int64(Int32.max) + 1)...Int64(UInt32.max)).contains(milliamps)
            ? Int64(Int32(bitPattern: UInt32(milliamps))) : milliamps
        guard (1...100_000).contains(millivolts), (-100_000...100_000).contains(current) else {
            return .unavailable
        }
        return .measured(draw: Double(max(0, -current)) * Double(millivolts) / 1e6, isCharging: current > 0)
    }
}

struct BatteryHealth: Sendable {
    let capacity: Double?
    let cycles: Int?

    init(nominalCapacity: Int?, designCapacity: Int?, cycleCount: Int?) {
        if let nominalCapacity, let designCapacity, nominalCapacity > 0, designCapacity > 0 {
            capacity = min(1, Double(nominalCapacity) / Double(designCapacity))
        } else {
            capacity = nil
        }
        cycles = cycleCount.flatMap { $0 >= 0 ? $0 : nil }
    }

    var label: String? {
        let parts = [capacity.map { "\(SystemValueText.percent($0).label) health" },
                     cycles.map { "\($0.formatted()) \($0 == 1 ? "cycle" : "cycles")" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct SystemEnergy: Sendable {
    let battery: BatteryPower
    let thermal: ProcessInfo.ThermalState
    var health: BatteryHealth?

    var thermalLabel: String {
        switch thermal {
        case .nominal: "Not hot"
        case .fair: "A little warm"
        case .serious: "Hot, may slow down"
        case .critical: "Too hot, slowed down"
        @unknown default: "Heat unknown"
        }
    }
}

struct SystemBytes: Equatable, Sendable {
    let input: UInt64
    let output: UInt64

    func rate(since previous: Self, seconds: Double) -> SystemRate? {
        guard seconds > 0, let input = systemDelta(input, previous.input),
              let output = systemDelta(output, previous.output) else { return nil }
        return SystemRate(input: Double(input) / seconds, output: Double(output) / seconds)
    }

    static func combinedRate<Key: Hashable>(current: [Key: Self], previous: [Key: Self],
                                            seconds: Double) -> SystemRate? {
        if current.isEmpty && previous.isEmpty { return SystemRate(input: 0, output: 0) }
        var total: SystemRate?
        for (key, counters) in current {
            guard let baseline = previous[key], let rate = counters.rate(since: baseline, seconds: seconds)
            else { continue }
            total = SystemRate(input: (total?.input ?? 0) + rate.input, output: (total?.output ?? 0) + rate.output)
        }
        return total
    }
}

struct SystemRate: Equatable, Sendable {
    let input: Double
    let output: Double
    var total: Double { input + output }
}

func systemDelta(_ current: UInt64, _ previous: UInt64) -> UInt64? {
    current >= previous ? current - previous : nil
}

enum SystemReading: Sendable {
    case loading
    case waitingForBaseline
    case unavailable
    case cpu(CPULoad)
    case memory(SystemMemory)
    case energy(SystemEnergy)
    case disk(SystemRate, freeSpace: UInt64? = nil)
    case network(SystemRate)

    var displayValue: Double? {
        if case .memory(let memory) = self { return memory.used }
        return graphValue
    }

    var graphValue: Double? {
        switch self {
        case .cpu(let load): load.total
        case .memory(let memory): memory.used / Double(memory.total)
        case .energy(let energy):
            if case .measured(let draw, _) = energy.battery { draw } else { nil }
        case .disk(let rates, _), .network(let rates): rates.total
        case .loading, .waitingForBaseline, .unavailable: nil
        }
    }
}

struct SystemAppValue: Identifiable, Equatable, Sendable {
    let id: String
    let value: Double
    var demoName: String?
    var demoSymbol: String?
}

enum SystemRanking: Sendable {
    case loading
    case unavailable
    case readings([SystemAppValue])

    static func group(_ readings: [(path: String, value: Double)]) -> Self {
        guard !readings.isEmpty else { return .unavailable }
        var totals: [String: Double] = [:]
        for (path, value) in readings where value > 0 {
            totals[path, default: 0] += value
        }
        let apps = totals.map { SystemAppValue(id: $0.key, value: $0.value) }
        let ranked = apps.sorted { a, b in a.value == b.value ? a.id < b.id : a.value > b.value }
        return .readings(Array(ranked.prefix(3)))
    }
}

func outerAppPath(_ executablePath: String) -> String? {
    let components = executablePath.split(separator: "/")
    guard executablePath.hasPrefix("/"),
          let end = components.firstIndex(where: { $0.lowercased().hasSuffix(".app") }) else { return nil }
    return "/" + components[...end].joined(separator: "/")
}

struct SystemValueText: Equatable {
    let number: String
    let unit: String

    var label: String {
        unit == "%" ? number + unit : "\(number) \(unit)"
    }

    static func percent(_ ratio: Double) -> Self {
        Self(number: (ratio * 100).formatted(.number.precision(.fractionLength(0))), unit: "%")
    }

    static func watts(_ value: Double) -> Self {
        let unit = value > 0 && value < 1 ? "mW" : "W"
        return scale(unit == "mW" ? value * 1000 : value, unit: unit)
    }

    static func bytes(_ bytes: Double, perSecond: Bool = false) -> Self {
        scaled(bytes, units: ["B", "KB", "MB", "GB", "TB", "PB"], suffix: perSecond ? "/s" : "")
    }

    static func bitsPerSecond(_ bits: Double) -> Self {
        scaled(bits, units: ["b", "kb", "Mb", "Gb", "Tb", "Pb"], suffix: "/s")
    }

    private static func scaled(_ amount: Double, units: [String], suffix: String) -> Self {
        var value = amount
        var index = 0
        while value >= 999.5 && index < units.count - 1 {
            value /= 1000
            index += 1
        }
        return scale(value, unit: units[index] + suffix)
    }

    private static func scale(_ value: Double, unit: String) -> Self {
        Self(number: value.formatted(.number.precision(.fractionLength(value < 10 && value > 0 ? 0...1 : 0...0))),
             unit: unit)
    }
}

extension SystemResource {
    func appValue(_ value: Double) -> SystemValueText {
        switch self {
        case .cpu: .percent(value)
        case .memory: .bytes(value)
        case .energy: .watts(value)
        case .disk, .network: .bytes(value, perSecond: true)
        }
    }
}
