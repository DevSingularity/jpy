import SwiftUI

/// The words for a switch, the same in a tile and in a row.
struct SwitchLabels {
    let title: String
    let symbol: String
    let on: String
    let off: String
    /// What the button does next.
    let turnOn: String
    let turnOff: String
    let turnOnSpoken: String
    let turnOffSpoken: String

    static let darkMode = SwitchLabels(title: "Dark mode", symbol: "circle.lefthalf.filled", on: "On", off: "Off", turnOn: "Turn on", turnOff: "Turn off",
                                       turnOnSpoken: "Turn on dark mode", turnOffSpoken: "Turn off dark mode")
    static let desktopIcons = SwitchLabels(title: "Desktop icons", symbol: "menubar.dock.rectangle", on: "Hidden", off: "Shown", turnOn: "Hide", turnOff: "Show",
                                           turnOnSpoken: "Hide the desktop icons", turnOffSpoken: "Show the desktop icons")

    func state(_ isOn: Bool?) -> String { isOn.map { $0 ? on : off } ?? "Not on this Mac" }
}

struct SwitchTile: View {
    let model: MacSwitch
    let labels: SwitchLabels

    var body: some View {
        ToolTile(symbol: labels.symbol, title: labels.title, isOn: model.isOn == true) {
            Text(labels.state(model.isOn)).font(.islandValue).lineLimit(1).minimumScaleFactor(0.7)
        } controls: {
            SwitchButton(model: model, labels: labels, isWide: true)
        }
    }
}

struct SwitchRow: View {
    let model: MacSwitch
    let labels: SwitchLabels

    var body: some View {
        ToolRow(symbol: labels.symbol, title: labels.title, detail: labels.state(model.isOn), isOn: model.isOn == true) {
            SwitchButton(model: model, labels: labels, isWide: false)
        }
    }
}

private struct SwitchButton: View {
    let model: MacSwitch
    let labels: SwitchLabels
    let isWide: Bool

    var body: some View {
        let isOn = model.isOn == true
        ToolButton(title: isOn ? labels.turnOff : labels.turnOn, isWide: isWide) { model.toggle() }
            .disabled(model.isOn == nil)
            .accessibilityLabel(isOn ? labels.turnOffSpoken : labels.turnOnSpoken)
    }
}
