import SwiftUI

struct DevicesView: View {
    let model: DevicesModel
    let state: NotchState
    let size: ActivitySize
    @Environment(\.openURL) private var openURL

    private static let halfRows = 2
    private static let columnRows = 3

    private var warnBelow: Int { model.options.warnBelow }

    var body: some View {
        let shown = model.shown
        let hero = DevicesOptions.lowest(shown)
        Tile(glow: hero?.battery.lowest.map { $0 < warnBelow } == true ? Theme.red : nil) {
            if let hero, let level = hero.battery.lowest {
                devices(hero, level, shown.filter { $0.id != hero.id })
            } else if shown.count == 1 {
                Notice(symbol: shown[0].kind.symbol, title: model.options.name(of: shown[0]), message: "No battery level")
            } else if !shown.isEmpty {
                // Nothing reports a level, so nothing deserves the big number.
                HStack(spacing: 24) {
                    rows(shown.prefix(Self.columnRows), more: 0)
                    if size == .full, shown.count > Self.columnRows { rows(shown.dropFirst(Self.columnRows).prefix(Self.columnRows), more: 0) }
                }
            } else {
                notice
            }
        }
    }

    @ViewBuilder
    private func devices(_ hero: Device, _ level: Int, _ others: [Device]) -> some View {
        let heroView = DeviceHero(device: hero, level: level, name: model.options.name(of: hero), warnBelow: warnBelow, timeLeft: model.timeLeft(hero), isWide: size == .full)
        if others.isEmpty {
            heroView
        } else if size == .half {
            HStack(spacing: 14) {
                heroView.frame(width: 116)
                rows(others.prefix(Self.halfRows), more: others.count - Self.halfRows)
            }
        } else {
            let visible = others.prefix(Self.columnRows * 2)
            HStack(spacing: 24) {
                // With one column beside it, the hero takes the other half.
                heroView.frame(maxWidth: visible.count > Self.columnRows ? 176 : .infinity)
                rows(visible.prefix(Self.columnRows), more: 0)
                if visible.count > Self.columnRows { rows(visible.dropFirst(Self.columnRows), more: 0) }
            }
        }
    }

    private func rows(_ devices: ArraySlice<Device>, more: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(devices) { DeviceRow(device: $0, name: model.options.name(of: $0), warnBelow: warnBelow) }
            if more > 0 {
                Text("\(more) more on a whole page").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .full ? .leading : .topLeading)
    }

    @ViewBuilder
    private var notice: some View {
        switch model.report?.state {
        case nil where model.hasFailed:
            Notice(symbol: "exclamationmark.triangle.fill", title: "Could not read your devices", actionTitle: "Try again", action: model.retry)
        case nil:
            Notice(symbol: ActivityID.devices.symbol, title: "Looking for devices")
        case .off:
            Notice(symbol: ActivityID.devices.symbol, title: "Bluetooth is off", message: "Turn it on to see your devices.",
                   actionTitle: "Open System Settings") { openURL(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!) }
        case .unauthorized:
            Notice(symbol: "lock.fill", title: "Bluetooth access is off", message: "Allow jpy under Bluetooth in System Settings.",
                   actionTitle: "Open System Settings") { openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!) }
        case .on:
            if model.devices.contains(where: \.isConnected) {
                Notice(symbol: ActivityID.devices.symbol, title: "Your devices are hidden", message: "Choose what shows in Settings.")
            } else {
                Notice(symbol: ActivityID.devices.symbol, title: "Nothing connected", message: "Headphones, mice and keyboards show up here.")
            }
        }
    }
}
