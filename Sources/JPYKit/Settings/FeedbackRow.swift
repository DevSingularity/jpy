import SwiftUI

struct FeedbackRow: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        LabeledContent {
            Button("Open GitHub") { openURL(URL(string: "https://github.com/DevSingularity/jpy/issues")!) }
        } label: {
            Text("Send feedback")
            Text("Something broken, an idea or a question.")
        }
    }
}
