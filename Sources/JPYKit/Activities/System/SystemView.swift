import SwiftUI

struct SystemView: View {
    let model: SystemModel
    let size: ActivitySize

    private var full: Bool { size == .full }
    private var resource: SystemResource { model.resource }
    private var tint: Color {
        model.options.warns(for: resource, reading: model.current.reading) ? Theme.orange : ActivityID.system.tint
    }

    var body: some View {
        let current = model.current
        Tile {
            if model.speed.isShown {
                VStack(alignment: .leading, spacing: 8) {
                    selector
                    SpeedView(speed: model.speed, size: size)
                }
            } else if current.isWaitingForFirstReading {
                readingNotice
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    selector
                    readingsAndApps(current)
                }
            }
        }
    }

    private var readingNotice: some View {
        Notice(symbol: "waveform", title: "Loading readings", message: "Updates every \(model.options.refresh.seconds) seconds.")
    }

    private func readingsAndApps(_ current: SystemSeries) -> some View {
        HStack(alignment: .top, spacing: full ? 18 : 12) {
            if full && (current.reading.graphValue != nil || current.history.contains { $0 != nil }) {
                reading(current.reading)
                    .frame(width: 143, alignment: .leading)
                fullTrend(current)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    reading(current.reading)
                    if current.reading.graphValue != nil {
                        graph(current)
                    }
                }
            }
            if model.options.topApps > 0 {
                SystemAppList(resource: resource, options: model.options, ranking: current.ranking)
                    .frame(width: full ? 196 : 140, alignment: .leading)
            }
        }
    }

    private var selector: some View {
        HStack(spacing: 4) {
            ForEach(model.options.readings) { option in
                if full {
                    SystemResourceButton(title: option.title, symbol: option.symbol, selected: isSelected(option), tint: tint) { show(option) }
                } else {
                    IconButton(symbol: option.symbol, label: option.title,
                               tint: isSelected(option) ? tint : Theme.secondary, isSelected: isSelected(option)) { show(option) }
                }
            }
            Spacer(minLength: 4)
            if !full {
                Text(model.speed.isShown ? "Speed test" : resource.title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }
            if model.speed.isShown || resource == .network { speedButton }
        }
        .frame(height: 28)
    }

    @ViewBuilder
    private var speedButton: some View {
        let isShown = model.speed.isShown
        if full {
            SystemResourceButton(title: "Speed test", symbol: SpeedView.symbol, selected: isShown, tint: ActivityID.system.tint) { model.speed.isShown = true }
        } else {
            IconButton(symbol: SpeedView.symbol, label: "Speed test", tint: isShown ? ActivityID.system.tint : Theme.secondary, isSelected: isShown) { model.speed.isShown = true }
        }
    }

    private func isSelected(_ option: SystemResource) -> Bool { !model.speed.isShown && resource == option }

    private func show(_ option: SystemResource) {
        model.speed.isShown = false
        model.resource = option
    }

    @ViewBuilder
    private func reading(_ reading: SystemReading) -> some View {
        switch reading {
        case .loading, .waitingForBaseline:
            readingNotice
        case .unavailable:
            Notice(symbol: "waveform.slash", title: "Could not read this", message: "jpy tries again in a moment.")
        case .cpu(let load):
            hero(.percent(load.total), detail: "In use") {
                if full {
                    HStack(spacing: 8) {
                        detailLine("User", .percent(load.user))
                        detailLine("System", .percent(load.system))
                    }
                }
            }
        case .memory(let memory):
            hero(.bytes(memory.used), detail: memory.pressureLabel) {
                if full { detailLine("Physical memory", .bytes(Double(memory.total))) }
            }
        case .energy(let energy):
            switch energy.battery {
            case .measured(let draw, let charging):
                hero(.watts(draw), detail: charging ? "Battery charging" : "Battery draw") {
                    Text(energy.thermalLabel)
                    if full, let health = energy.health?.label {
                        Text(health)
                            .help("Estimated maximum capacity and charge cycles")
                    }
                }
            case .noBattery:
                Notice(symbol: "bolt.slash", title: "No battery", message: energy.thermalLabel)
            case .unavailable:
                Notice(symbol: "bolt.slash", title: full ? "Could not read the battery" : "Could not read this",
                       message: [energy.thermalLabel, full ? energy.health?.label : nil].compactMap { $0 }.joined(separator: " · "))
            }
        case .disk(let rate, let freeSpace):
            throughput(rate, detail: "Read + write", input: "Read", output: "Write", freeSpace: freeSpace)
        case .network(let rate):
            throughput(rate, detail: "Download + upload", input: "Down", output: "Up")
        }
    }

    private func throughput(_ rate: SystemRate, detail: String, input: String, output: String,
                            freeSpace: UInt64? = nil) -> some View {
        let options = model.options
        let free = freeSpace.map { "\(SystemValueText.bytes(Double($0)).label) free" }
        return hero(options.value(for: resource, amount: rate.total), detail: full ? free ?? detail : detail) {
            if full {
                detailLine(input, options.value(for: resource, amount: rate.input))
                detailLine(output, options.value(for: resource, amount: rate.output))
            } else if let free {
                Text(free)
            }
        }
    }

    private func hero<Details: View>(_ value: SystemValueText, detail: String,
                                    @ViewBuilder details: () -> Details) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // Rolling it on every update costs more than all the rest of System together.
                Text(value.number).font(.islandHero).opticalMargin(value.number).minimumScaleFactor(0.7)
                Text(value.unit).font(.islandValue).foregroundStyle(Theme.secondary).fixedSize()
            }
            .foregroundStyle(Theme.primary)
            .lineLimit(1)
            .spoken(resource.title, value: model.options.warns(for: resource, reading: model.current.reading)
                    ? "\(value.label), above warning level" : value.label)
            Text(detail)
                .foregroundStyle(Theme.secondary)
            VStack(alignment: .leading, spacing: 0, content: details)
                .foregroundStyle(Theme.secondary)
        }
        .font(.islandCaption)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detailLine(_ title: String, _ value: SystemValueText) -> some View {
        HStack(spacing: 4) {
            Text(title)
            Text(value.label)
                .foregroundStyle(Theme.primary)
        }
        .accessibilityElement(children: .combine)
    }

    private func fullTrend(_ series: SystemSeries) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Last 24 seconds")
                Spacer()
                Text(peakText(series))
            }
            .font(.islandCaption)
            .foregroundStyle(Theme.secondary)
            .accessibilityHidden(true)
            graph(series)
            if case .memory(let memory) = series.reading {
                SystemMemoryBar(memory: memory, tint: tint)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func graph(_ series: SystemSeries) -> some View {
        let readings = series.history.compactMap { $0 }
        return SystemAreaGraph(history: series.history, peak: peak(series), tint: tint,
                               sampleCapacity: SystemSeries.window / model.options.refresh.seconds)
            .spoken("Last 24 seconds", value: historyRange(readings))
    }

    private func historyRange(_ readings: [Double]) -> String {
        guard let low = readings.min(), let high = readings.max() else { return "Reading" }
        func label(_ value: Double) -> String {
            resource == .memory ? SystemValueText.percent(value).label : model.options.value(for: resource, amount: value).label
        }
        return low == high ? label(high) : "\(label(low)) to \(label(high))"
    }

    private func peak(_ series: SystemSeries) -> Double {
        switch resource {
        case .cpu, .memory: 1
        case .energy: max(1, series.history.compactMap { $0 }.max() ?? 0)
        case .disk: max(1_000, series.history.compactMap { $0 }.max() ?? 0)
        case .network: max(model.options.networkUnit == .bits ? 125 : 1_000, series.history.compactMap { $0 }.max() ?? 0)
        }
    }

    private func peakText(_ series: SystemSeries) -> String {
        if case .memory(let memory) = series.reading {
            return SystemValueText.bytes(Double(memory.total)).label
        }
        return model.options.value(for: resource, amount: peak(series)).label
    }
}

private struct SystemResourceButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let tint: Color
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.islandBody)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(selected ? Theme.ink : Theme.secondary)
                .background(selected ? tint : (hovering ? Theme.raisedHover : .clear), in: .capsule)
                .contentShape([.interaction, .focusEffect], .capsule)
        }
        .buttonStyle(BareButtonStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
