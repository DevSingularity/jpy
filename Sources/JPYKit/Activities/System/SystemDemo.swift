enum SystemDemo {
    static let series: [SystemResource: SystemSeries] = [
        .cpu: make(
            reading: .cpu(CPULoad(user: 0.24, system: 0.08, idle: 0.68)),
            history: [0.08, 0.11, 0.09, 0.19, 0.36, 0.58, 0.46, 0.25, 0.16, 0.23, 0.29, 0.32],
            apps: [("Safari", "safari.fill", 0.48), ("Xcode", "hammer.fill", 0.26), ("Music", "music.note", 0.09)]
        ),
        .memory: make(
            reading: .memory(SystemMemory(app: 5_600_000_000, wired: 2_300_000_000,
                                          compressed: 1_500_000_000, total: 16_000_000_000, pressure: 1)),
            history: [0.49, 0.50, 0.51, 0.54, 0.53, 0.56, 0.57, 0.55, 0.58, 0.61, 0.60, 0.5875],
            apps: [("Xcode", "hammer.fill", 2.1e9), ("Safari", "safari.fill", 1.4e9), ("Mail", "envelope.fill", 534e6)]
        ),
        .energy: make(
            reading: .energy(SystemEnergy(battery: .measured(draw: 8.4, isCharging: false), thermal: .nominal, health: .init(nominalCapacity: 4940, designCapacity: 5200, cycleCount: 82))),
            history: [4.2, 4.1, 5.6, 7.8, 6.2, 5.8, 4.1, 8.5, 9.2, 7.4, 6.5, 8.4],
            apps: [("Safari", "safari.fill", 0.92), ("Xcode", "hammer.fill", 0.46), ("Music", "music.note", 0.11)]
        ),
        .disk: make(
            reading: .disk(SystemRate(input: 21.4e6, output: 7.6e6), freeSpace: 186_000_000_000),
            history: [4, 12, 14, 9, 16, 8, 34, 17, 11, 20, 17, 29].map { $0 * 1e6 },
            apps: [("Xcode", "hammer.fill", 7.2e6), ("Safari", "safari.fill", 2.1e6), ("Finder", "folder.fill", 0.8e6)]
        ),
        .network: make(
            reading: .network(SystemRate(input: 1.5e6, output: 0.3e6)),
            history: [0.1, 0.7, 1.3, 1.2, 0.5, 0.4, 2.4, 1.5, 1.4, 0.9, 1.2, 1.8].map { $0 * 1e6 },
            apps: [("Safari", "safari.fill", 1.2e6), ("Mail", "envelope.fill", 0.2e6), ("Music", "music.note", 0.1e6)]
        )
    ]

    private static func make(reading: SystemReading, history: [Double],
                             apps: [(name: String, symbol: String, value: Double)]) -> SystemSeries {
        SystemSeries(reading: reading, ranking: .readings(apps.map {
            SystemAppValue(id: $0.name, value: $0.value, demoName: $0.name, demoSymbol: $0.symbol)
        }), history: history.map(Optional.some))
    }
}
