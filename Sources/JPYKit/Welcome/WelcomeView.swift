import SwiftUI

/// The first run, in four steps. Needs a window whose content reaches the top edge, see `WelcomeWindow`.
struct WelcomeView: View {
    static let size = CGSize(width: 720, height: 540)

    /// The old step goes at once. Faded into each other, two pages of text are unreadable.
    private static let step = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)

    @State private var model: WelcomeModel
    @AccessibilityFocusState private var titleFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let finish: () -> Void

    init(model: WelcomeModel, finish: @escaping () -> Void) {
        _model = State(initialValue: model)
        self.finish = finish
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.step.opensIsland {
                WelcomeIsland(stage: model.stage).transition(Self.step)
                if model.step == .hello { Text("Sample data. Yours comes later.").font(.callout).foregroundStyle(.secondary).padding(.top, 6).transition(Self.step) }
            } else {
                Color.clear.frame(height: 24)
            }
            VStack(spacing: 0) {
                if model.step == .hello {
                    heading.frame(maxHeight: .infinity)
                } else {
                    heading
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(.horizontal, 28)
            .id(model.step)
            .transition(Self.step)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background { WindowMaterial().ignoresSafeArea() }
        .ignoresSafeArea()
        .onChange(of: WelcomeLayout(model.services.preferences.values)) { model.followPreferences() }
        .onChange(of: WelcomeGesture.Snapshot(model.services.state)) { model.islandChanged(from: $0, to: $1) }
    }

    private var heading: some View {
        VStack(spacing: 4) {
            if model.step == .hello {
                AppIcon().scaleEffect(72.0 / 1024).frame(width: 72, height: 72).padding(.bottom, 10).accessibilityHidden(true)
            }
            Text(title)
                .font(model.step == .hello ? .largeTitle.weight(.semibold) : .title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
            Text(subtitle).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .hello: EmptyView()
        case .choose: WelcomeChoices(model: model)
        case .permissions: WelcomePermissions(model: model)
        case .open: WelcomeGestures(model: model)
        }
    }

    private var title: String {
        switch model.step {
        case .hello: "Welcome to jpy"
        case .choose: "What do you want it for?"
        case .permissions: model.permissions.isEmpty ? model.asksLater ? "Nothing to allow yet" : "Nothing to allow" : "What it needs from macOS"
        case .open: "How to open it"
        }
    }

    private var subtitle: String {
        switch model.step {
        case .hello: "It turns the notch into a place for the things you check all day."
        case .choose: "Pick any, or keep the pages above. What is in them is sample data."
        case .permissions: model.permissions.isEmpty ? model.asksLater ? "macOS asks when you first capture something." : "What you picked works without permissions." : "All of it is optional, and you can allow it later."
        case .open: model.services.state.metrics.hasNotch ? "Try it now on the notch at the top of your screen." : "Try it now on the black island at the top of your screen."
        }
    }

    private var footer: some View {
        ZStack {
            Text("Step \(model.step.rawValue + 1) of \(WelcomeStep.allCases.count)").font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Back") { move(to: model.step.previous) }
                    .keyboardShortcut(.cancelAction)
                    .disabled(model.step.previous == nil)
                Spacer()
                // The last step says what is on and where Quit is, so nobody skips past it.
                if let next = model.step.next, next != .open { Button("Skip") { move(to: .open) }.help("Keeps what you chose so far") }
                Button(model.step.next == nil ? "Done" : "Continue") { model.step.next == nil ? done() : move(to: model.step.next) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
    }

    private func done() { if model.finish() { finish() } }

    private func move(to step: WelcomeStep?) {
        guard let step else { return }
        withAnimation(reduceMotion ? nil : Theme.content) { model.go(to: step) }
        titleFocused = true
    }
}

/// The real island with sample data, hanging from the top edge of the window. It takes no clicks.
private struct WelcomeIsland: View {
    let stage: Services
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Leaves room for the window buttons on the left.
    private static let openScale = 0.7

    private var isOpen: Bool { stage.state.phase == .open }

    var body: some View {
        let open = NotchLayout.open(stage.state.metrics).size
        let scale = isOpen ? Self.openScale : 1
        NotchRootView(services: stage)
            .frame(width: open.width, height: open.height)
            .scaleEffect(scale, anchor: .top)
            .frame(width: WelcomeView.size.width, height: isOpen ? open.height * scale : 56, alignment: .top)
            .animation(reduceMotion ? nil : isOpen ? Theme.open : Theme.close, value: isOpen)
            .allowsHitTesting(false)
            .spoken(isOpen ? "Preview of the open notch" : "Preview of the closed notch",
                    value: isOpen ? shown : stage.compactItems.map(\.activity.title).formatted())
    }

    private var shown: String {
        let page = stage.currentPage
        return (stage.state.solo.map { [$0] } ?? [page.left, page.right].compactMap { $0 }).map(\.title).formatted()
    }
}

private struct WindowMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .underWindowBackground
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
