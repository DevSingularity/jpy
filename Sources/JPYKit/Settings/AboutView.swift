import SwiftUI

struct AboutView: View {
    var body: some View {
        VStack(spacing: 10) {
            AppIcon().scaleEffect(0.11).frame(width: 112, height: 112)
            Text("jpy").font(.system(size: 28, weight: .bold, design: .rounded))
            Text(AppVersion.current.map { "Version \($0.description)" } ?? "Development build").foregroundStyle(.secondary)
            Text("Free and open source under the MIT licence.").padding(.top, 4)
            Link("What is new", destination: Release.allPages)
            Link("Source code", destination: URL(string: "https://github.com/DevSingularity/jpy")!)
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
