import SwiftUI

enum BatteryTint {
    /// Red matches the level people chose to be warned at. Orange gives notice before that.
    static func color(_ level: Int, warnBelow: Int = 20) -> Color {
        let low = warnBelow > 0 ? warnBelow : 10
        if level < low { return Theme.red }
        return level < low + 15 ? Theme.orange : Theme.green
    }
}

struct BatteryBar: View {
    let level: Int
    let warnBelow: Int
    var height: CGFloat = 6

    var body: some View {
        Capsule().fill(Theme.track)
            .frame(height: height)
            .overlay {
                GeometryReader { proxy in
                    Capsule().fill(Theme.lit(BatteryTint.color(level, warnBelow: warnBelow)))
                        .frame(width: max(height, proxy.size.width * Double(level) / 100))
                }
            }
            .animation(Theme.content, value: level)
            .accessibilityHidden(true)
    }
}

/// Low without having to tell red from green.
private struct LowMark: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.red).help("Low battery")
    }
}

/// The device that runs out first, with each of its parts.
struct DeviceHero: View {
    let device: Device
    let level: Int
    let name: String
    let warnBelow: Int
    var timeLeft: String?
    var isWide = false

    private var hasParts: Bool { !device.battery.parts.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: device.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary).frame(width: 18)
                Text(name).font(.islandTitle).lineLimit(1)
            }
            .frame(height: 18)
            if isWide, !hasParts { Spacer(minLength: 0) }
            HStack(spacing: 6) {
                Text("\(level)%")
                    .font(isWide && !hasParts ? .islandDisplay : .islandHero)
                    .contentTransition(.numericText())
                    .opticalMargin("\(level)", size: isWide && !hasParts ? 56 : 38)
                    .animation(Theme.content, value: level)
                if level < warnBelow { LowMark() }
            }
            .frame(height: isWide && !hasParts ? 60 : 44)
            .padding(.top, 2)
            if !hasParts { BatteryBar(level: level, warnBelow: warnBelow).padding(.vertical, 4) }
            if let timeLeft {
                Text(timeLeft).font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                    .help("From how fast it ran down while connected to this Mac")
            }
            if !isWide || hasParts { Spacer(minLength: 0) }
            if hasParts { parts }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(name)
        .spoken(name, value: [device.battery.spoken(warnBelow: warnBelow), timeLeft].compactMap { $0 }.joined(separator: ", "))
    }

    private var parts: some View {
        HStack(spacing: 8) {
            ForEach(device.battery.parts) { part in
                VStack(alignment: .leading, spacing: 1) {
                    BatteryBar(level: part.level, warnBelow: warnBelow, height: 4).padding(.bottom, 3)
                    Text("\(part.level)").font(.islandTitle)
                    Text(part.title).font(.islandCaption).foregroundStyle(Theme.secondary)
                }
                .lineLimit(1)
            }
        }
    }
}

/// The icon sits in a ring of what is left.
struct DeviceRow: View {
    let device: Device
    let name: String
    let warnBelow: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: device.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(device.battery.lowest == nil ? Theme.secondary : Theme.primary)
                .frame(width: 32, height: 32)
                .background {
                    if let level = device.battery.lowest {
                        Ring(progress: Double(level) / 100, tint: BatteryTint.color(level, warnBelow: warnBelow))
                    } else {
                        Circle().fill(Theme.raised)
                    }
                }
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.islandTitle)
                HStack(spacing: 4) {
                    detail.font(.islandCaption).foregroundStyle(Theme.secondary)
                    if let level = device.battery.lowest, level < warnBelow { LowMark() }
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 36)
        .help(name)
        .spoken(name, value: device.battery.spoken(warnBelow: warnBelow))
    }

    @ViewBuilder
    private var detail: some View {
        let parts = device.battery.parts
        if parts.isEmpty {
            Text(device.battery.lowest.map { "\($0)%" } ?? "No battery level").contentTransition(.numericText())
        } else {
            ViewThatFits(in: .horizontal) {
                Text(parts.map(\.brief).joined(separator: "  ")).fixedSize()
                Text(parts.filter { $0.title != "Case" }.map(\.brief).joined(separator: "  "))
            }
        }
    }
}

struct MacCharging: Equatable {
    var level: Double
    var details: ChargerDetails

    var percent: Int { Int((level * 100).rounded()) }
    var line: String { details.text() ?? "Charging" }
    /// What fits a narrow row: the time says more than the watts.
    var lines: [String] {
        [details.text(), details.text(isShort: true), ChargerDetails(fullAt: details.fullAt).text(isShort: true)].compactMap { $0 } + ["Charging"]
    }
    var spoken: String {
        ["\(percent) percent", "charging", details.watts.map { "\($0) watts" }, details.fullText()].compactMap { $0 }.joined(separator: ", ")
    }
}

/// This Mac, only while it charges. The bolt says so, the ring how far it is.
struct MacRow: View {
    let mac: MacCharging

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "bolt.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.primary).frame(width: 32, height: 32)
                .background { Ring(progress: mac.level, tint: Theme.green) }
            VStack(alignment: .leading, spacing: 0) {
                Text("This Mac, \(mac.percent)%").font(.islandTitle).contentTransition(.numericText())
                // By place: without the time two of them are the same, and SwiftUI ends the app over that.
                ViewThatFits(in: .horizontal) { ForEach(Array(mac.lines.enumerated()), id: \.offset) { Text($0.element).fixedSize() } }
                    .font(.islandCaption).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: 36)
        .help("This Mac, \(mac.line)")
        .spoken("This Mac", value: mac.spoken)
    }
}

/// Headphones or a speaker that is away. The whole row connects it.
struct ConnectRow: View {
    let device: Device
    let name: String
    let isConnecting: Bool
    let connect: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: connect) {
            HStack(spacing: 8) {
                Image(systemName: device.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .frame(width: 32, height: 32)
                    .background { Circle().fill(isHovering ? Theme.raisedHover : Theme.raised) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).font(.islandTitle).foregroundStyle(Theme.secondary)
                    Text(isConnecting ? "Connecting" : "Connect").font(.islandCaption).foregroundStyle(isConnecting ? Theme.secondary : ActivityID.devices.tint)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 36)
            .contentShape([.interaction, .focusEffect], .rect(cornerRadius: 10))
        }
        .buttonStyle(BareButtonStyle())
        .allowsHitTesting(!isConnecting)
        .onHover { isHovering = $0 }
        .help(isConnecting ? "Connecting \(name)" : "Connect \(name)")
        .accessibilityLabel(isConnecting ? "Connecting \(name)" : "Connect \(name)")
    }
}

private extension BatteryLevels.Part {
    var brief: String { short.isEmpty ? "\(level)%" : "\(short) \(level)" }
}

private extension BatteryLevels {
    func spoken(warnBelow: Int) -> String {
        guard let lowest else { return "No battery level" }
        return levels + (lowest < warnBelow ? ", low" : "")
    }

    private var levels: String {
        if !parts.isEmpty { return parts.map { "\($0.title) \($0.level) percent" }.joined(separator: ", ") }
        return lowest.map { "\($0) percent" } ?? ""
    }
}
