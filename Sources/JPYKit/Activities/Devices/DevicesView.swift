import SwiftUI

struct DevicesView: View {
    let model: DevicesModel
    let state: NotchState
    let size: ActivitySize
    /// While its battery charges.
    var mac: MacCharging?
    @Environment(\.openURL) private var openURL

    private static let halfRows = 2
    private static let columnRows = 3

    private var warnBelow: Int { model.options.warnBelow }

    var body: some View {
        let shown = model.shown, away = model.away
        let hero = DevicesOptions.lowest(shown)
        Tile {
            if let failure = model.failure {
                notConnected(failure)
            } else if let hero, let level = hero.battery.lowest {
                devices(hero, level, shown.filter { $0.id != hero.id } + away)
            } else if shown.count == 1, away.isEmpty, mac == nil {
                Notice(symbol: shown[0].kind.symbol, title: model.options.name(of: shown[0]), message: "No battery level")
            } else if case let all = shown + away, !all.isEmpty {
                // Nothing reports a level, so nothing deserves the big number.
                let first = Self.columnRows - macRows
                HStack(spacing: 24) {
                    rows(all.prefix(first), more: 0, mac: mac)
                    if size == .full, all.count > first { rows(all.dropFirst(first).prefix(Self.columnRows), more: 0) }
                }
            } else {
                notice
            }
        }
    }

    @ViewBuilder
    private func devices(_ hero: Device, _ level: Int, _ others: [Device]) -> some View {
        let heroView = DeviceHero(device: hero, level: level, name: model.options.name(of: hero), warnBelow: warnBelow, timeLeft: model.timeLeft(hero), isWide: size == .full)
        if others.isEmpty, mac == nil {
            heroView
        } else if size == .half {
            HStack(spacing: 14) {
                heroView.frame(width: 116)
                // The line about the rest takes the place of a third row.
                let fitting = (others.count + macRows <= Self.columnRows ? Self.columnRows : Self.halfRows) - macRows
                rows(others.prefix(fitting), more: others.count - fitting, mac: mac)
            }
        } else {
            let first = Self.columnRows - macRows, visible = others.prefix(first + Self.columnRows)
            HStack(spacing: 24) {
                // With one column beside it, the hero takes the other half.
                heroView.frame(maxWidth: visible.count > first ? 176 : .infinity)
                rows(visible.prefix(first), more: 0, mac: mac)
                if visible.count > first { rows(visible.dropFirst(first), more: 0) }
            }
        }
    }

    private var macRows: Int { mac == nil ? 0 : 1 }

    private func rows(_ devices: ArraySlice<Device>, more: Int, mac: MacCharging? = nil) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let mac { MacRow(mac: mac) }
            ForEach(devices) { device in
                let name = model.options.name(of: device)
                if device.isConnected {
                    DeviceRow(device: device, name: name, warnBelow: warnBelow)
                } else {
                    ConnectRow(device: device, name: name, isConnecting: model.connecting == device.id) { model.press(device) }
                        .disabled(model.connecting != nil && model.connecting != device.id)
                }
            }
            if more > 0 {
                Text("\(more) more on a whole page").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .full ? .leading : .topLeading)
    }

    private func notConnected(_ failure: DevicesModel.ConnectFailure) -> some View {
        let isForbidden = failure.outcome == .notAllowed
        return Notice(symbol: isForbidden ? "lock.fill" : failure.device.symbol, title: "Could not connect \(model.options.name(of: failure.device))", message: failure.outcome.advice,
                      actionTitle: isForbidden ? "Open System Settings" : "Try again", action: isForbidden ? openPrivacy : { model.press(failure.device) },
                      other: ("Not now", { _ = model.escape() }))
            .lineLimit(1)
    }

    private func openPrivacy() { openURL(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!) }

    @ViewBuilder
    private var notice: some View {
        switch model.report?.state {
        case nil where model.hasFailed:
            Notice(symbol: "exclamationmark.triangle.fill", title: "Could not read your devices", actionTitle: "Try again", action: model.retry)
        case nil:
            Notice(symbol: ActivityID.devices.symbol, title: "Loading devices")
        case .off:
            Notice(symbol: ActivityID.devices.symbol, title: "Bluetooth is off", message: "Turn it on to see your devices.",
                   actionTitle: "Open System Settings") { openURL(URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings")!) }
        case .unauthorized:
            Notice(symbol: "lock.fill", title: "Bluetooth access is off", message: "Allow jpy under Bluetooth in System Settings.",
                   actionTitle: "Open System Settings", action: openPrivacy)
        case .on:
            if model.devices.contains(where: \.isConnected) {
                Notice(symbol: ActivityID.devices.symbol, title: "Your devices are hidden", message: "Choose what shows in Settings.")
            } else {
                Notice(symbol: ActivityID.devices.symbol, title: "Nothing connected", message: mac.map { "This Mac is charging. \($0.line)." } ?? "Headphones, mice and keyboards show up here.")
            }
        }
    }
}
