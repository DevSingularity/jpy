import AppKit
import SwiftUI

final class FeedbackWindow: NSWindow {
    private let model: FeedbackModel

    init(model: FeedbackModel) {
        self.model = model
        super.init(contentRect: CGRect(origin: .zero, size: FeedbackView.size), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        title = "Feedback"
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: FeedbackView(model: model) { [weak self] in self?.close() })
        center()
    }

    /// Closing keeps what was written.
    override func close() {
        model.save()
        super.close()
    }
}

/// A form section on the General page.
struct FeedbackSettings: View {
    let open: () -> Void

    var body: some View {
        Section {
            LabeledContent {
                Button("Write…", action: open).accessibilityLabel("Feedback, write")
            } label: {
                Text("Feedback")
                Text("Report a bug, ask for something or say anything, with pictures and videos.")
            }
        }
    }
}

extension EnvironmentValues {
    /// Opens the feedback panel about something that failed. nil where there is no panel.
    var reportFailure: ((String) -> Void)? {
        get { self[ReportFailureKey.self] }
        set { self[ReportFailureKey.self] = newValue }
    }
}

private struct ReportFailureKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}
