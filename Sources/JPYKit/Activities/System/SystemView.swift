import SwiftUI

struct SystemView: View {
    let model: SystemModel
    let size: ActivitySize

    private var full: Bool { size == .full }
    private var resource: SystemResource { model.resource }
    private var tint: Color { ActivityID.system.tint }

    var body: some View {
        let current = model.current
        Tile {
            VStack(alignment: .leading, spacing: 8) {
                selector
                HStack(alignment: .top, spacing: full ? 18 : 12) {
                    if full && current.history.contains(where: { $0 != nil }) {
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
                    SystemAppList(resource: resource, ranking: current.ranking, full: full)
                        .frame(width: full ? 174 : 120, alignment: .leading)
                }
            }
        }
    }

    private var selector: some View {
        HStack(spacing: 4) {
            ForEach(SystemResource.allCases) { option in
                if full {
                    SystemResourceButton(resource: option, selected: resource == option) {
                        model.resource = option
                    }
                } else {
                    IconButton(symbol: option.symbol, label: option.title,
                               tint: resource == option ? tint : Theme.secondary, isSelected: resource == option) {
                        model.resource = option
                    }
                }
            }
            if !full {
                Spacer(minLength: 4)
                Text(resource.title)
                    .font(.islandTitle)
                    .foregroundStyle(Theme.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 28)
    }

    @ViewBuilder
    private func reading(_ reading: SystemReading) -> some View {
        switch reading {
        case .loading, .waitingForBaseline:
            Notice(symbol: "waveform", title: "Reading", message: "Updates every 2 seconds.")
        case .unavailable:
            Notice(symbol: "waveform.slash", title: "Could not read this", message: "jpy tries again in a moment.")
        case .cpu(let load):
            hero(.percent(load.total), detail: "In use") {
                if full {
                    HStack(spacing: 8) {
                        detailLine("User", .percent(load.user))
                        detailLine("System", .percent(load.system))
                    }
                    detailLine("Idle", .percent(load.idle))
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
                }
            case .noBattery:
                Notice(symbol: "bolt.slash", title: "No battery", message: energy.thermalLabel)
            case .unavailable:
                Notice(symbol: "bolt.slash", title: "Could not read the battery", message: energy.thermalLabel)
            }
        case .disk(let rate):
            throughput(rate, detail: "Read + write", input: "Read", output: "Write")
        case .network(let rate):
            throughput(rate, detail: "Download + upload", input: "Down", output: "Up")
        }
    }

    private func throughput(_ rate: SystemRate, detail: String, input: String, output: String) -> some View {
        hero(.bytes(rate.total, perSecond: true), detail: detail) {
            if full {
                detailLine(input, .bytes(rate.input, perSecond: true))
                detailLine(output, .bytes(rate.output, perSecond: true))
            }
        }
    }

    private func hero<Details: View>(_ value: SystemValueText, detail: String,
                                    @ViewBuilder details: () -> Details) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.number).font(.islandHero).minimumScaleFactor(0.75)
                Text(value.unit).font(.islandTitle)
            }
            .foregroundStyle(tint)
            .lineLimit(1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value.label)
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
                SystemMemoryBar(memory: memory)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func graph(_ series: SystemSeries) -> some View {
        let readings = series.history.compactMap { $0 }
        return SystemAreaGraph(history: series.history, peak: peak(series))
            .accessibilityLabel("Last 24 seconds")
            .accessibilityValue(historyRange(readings))
    }

    private func historyRange(_ readings: [Double]) -> String {
        guard let low = readings.min(), let high = readings.max() else { return "Reading" }
        func label(_ value: Double) -> String {
            resource == .memory ? SystemValueText.percent(value).label : resource.appValue(value).label
        }
        return low == high ? label(high) : "\(label(low)) to \(label(high))"
    }

    private func peak(_ series: SystemSeries) -> Double {
        switch resource {
        case .cpu, .memory: 1
        case .energy: max(1, series.history.compactMap { $0 }.max() ?? 0)
        case .disk, .network: max(1_000, series.history.compactMap { $0 }.max() ?? 0)
        }
    }

    private func peakText(_ series: SystemSeries) -> String {
        if case .memory(let memory) = series.reading {
            return SystemValueText.bytes(Double(memory.total)).label
        }
        return resource.appValue(peak(series)).label
    }
}

private struct SystemResourceButton: View {
    let resource: SystemResource
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(resource.title, systemImage: resource.symbol)
                .labelStyle(.titleAndIcon)
                .font(.islandBody)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(selected ? Theme.ink : Theme.secondary)
                .background(selected ? ActivityID.system.tint : (hovering ? Theme.raisedHover : .clear), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
