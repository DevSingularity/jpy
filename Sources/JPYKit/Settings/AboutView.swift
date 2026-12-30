import SwiftUI

struct AboutView: View {
    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "development" }

    var body: some View {
        VStack(spacing: 10) {
            AppIcon().scaleEffect(0.11).frame(width: 112, height: 112)
            Text("jpy").font(.system(size: 28, weight: .bold, design: .rounded))
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("Free and open source under the MIT licence.").padding(.top, 4)
            Link("Source code", destination: URL(string: "https://github.com/DevSingularity/jpy")!)
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
