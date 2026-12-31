import SwiftUI

/// The speed test, in place of the readings of System.
struct SpeedView: View {
    static let symbol = "gauge.with.dots.needle.67percent"

    let speed: SpeedTest
    let size: ActivitySize

    var body: some View {
        if speed.isRunning {
            notice("Testing your connection", "Up to a minute. You can close the notch meanwhile.", "Stop", speed.stop)
        } else if speed.hasFailed {
            notice("Could not test your connection", "Check that this Mac is online.", "Try again", speed.start)
        } else if let last = speed.last {
            result(last)
        } else {
            notice("Test your connection", SpeedTest.notice, "Start", speed.start)
        }
    }

    /// A `Notice` without its symbol, which stands in the button above and does not fit twice.
    private func notice(_ title: String, _ message: String, _ button: String, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            VStack(spacing: 4) {
                Text(title).font(.islandTitle)
                Text(message).font(.islandCaption).foregroundStyle(Theme.secondary)
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Button(button, action: action).buttonStyle(IslandButtonStyle(kind: .filled)).padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func result(_ last: SpeedResult) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: size == .full ? 18 : 8) {
                value("Download", .bitsPerSecond(last.download), SpeedResult.fileTime(last.download))
                value("Upload", .bitsPerSecond(last.upload), SpeedResult.fileTime(last.upload))
                if let response = last.response, let pace = last.pace {
                    value("Response", .init(number: "\(Int((response * 1000).rounded()))", unit: "ms"), size == .full ? pace.meaning : pace.title)
                        .help("\(pace.meaning) while something loads")
                }
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Text(size == .full ? "\(last.when()). A new test uses data and asks a server of Apple." : last.when())
                    .font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 0)
                Button("Test again", action: speed.start).buttonStyle(IslandButtonStyle()).help(SpeedTest.notice)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func value(_ title: String, _ value: SystemValueText, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if size == .half { Text(title).foregroundStyle(Theme.secondary) }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.number).font(size == .full ? .islandHero : .islandValue).opticalMargin(value.number, size: size == .full ? 38 : 22)
                Text(value.unit).font(size == .full ? .islandTitle : .islandCaption).foregroundStyle(Theme.secondary)
            }
            .fixedSize()
            .frame(height: size == .full ? 40 : nil)
            if size == .full {
                Text("\(Text(title).foregroundStyle(Theme.primary))  \(detail)").foregroundStyle(Theme.secondary)
            } else {
                Text(detail).foregroundStyle(Theme.secondary)
            }
        }
        .font(.islandCaption)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .spoken(title, value: "\(value.label), \(detail)")
    }
}
