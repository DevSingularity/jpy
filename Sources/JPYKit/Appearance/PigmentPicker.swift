import AppKit
import SwiftUI

extension Pigment {
    /// As people write a colour: `#FF6B2C`, `ff6b2c`, `f60`, `rgb(255, 107, 44)` or `hsl(18, 100%, 59%)`.
    init?(typed text: String) {
        let text = text.prefix(41).trimmingCharacters(in: .whitespaces), isBare = !text.isEmpty && text.allSatisfy(\.isHexDigit)
        guard let color = ClipboardColor(isBare ? "#" + text : text) else { return nil }
        self.init(Color(.sRGB, red: color.red, green: color.green, blue: color.blue))
    }

    var name: String {
        switch self {
        case .mac: "Same as this Mac"
        case .hue(let hue): hue.rawValue.capitalized
        case .custom: rawValue
        }
    }

    var hex: String { if case .custom = self { rawValue } else { Pigment(color).rawValue } }
}

/// A row for a form: our own colours, and any other. nil is the first one, when that means "leave it".
struct PigmentPicker: View {
    @Binding var selection: Pigment?
    let first: Pigment
    let firstTitle: String
    @State private var isChoosing = false

    private var hues: [Hue] { Hue.allCases.filter { .hue($0) != first && $0 != .brand } }
    private var chosen: Pigment { selection ?? first }
    private var isOther: Bool { chosen != first && !hues.contains { .hue($0) == chosen } }

    var body: some View {
        LabeledContent {
            HStack(spacing: 5) {
                swatch(first, title: firstTitle)
                Divider().frame(height: 16).padding(.horizontal, 3)
                ForEach(hues, id: \.self) { swatch(.hue($0), title: Pigment.hue($0).name) }
                other
            }
        } label: {
            Text("Colour")
            Text(chosen == first ? firstTitle : chosen.name)
        }
        .onDisappear(perform: ColourPanel.shared.close)
    }

    private func swatch(_ pigment: Pigment, title: String) -> some View {
        Button { choose(pigment) } label: { Dot(fill: pigment.color, isSelected: chosen == pigment) }
            .buttonStyle(.plain)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(chosen == pigment ? .isSelected : [])
    }

    private var other: some View {
        let title = isOther ? "Another colour, \(chosen.name)" : "Another colour"
        return Button { isChoosing = true } label: {
            Dot(fill: isOther ? AnyShapeStyle(chosen.color) : AnyShapeStyle(.quaternary), isSelected: isOther)
                .overlay { if !isOther { Image(systemName: "eyedropper").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) } }
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOther ? .isSelected : [])
        .popover(isPresented: $isChoosing, arrowEdge: .bottom) { ExactColour(pigment: chosen, choose: choose) { isChoosing = false } }
    }

    private func choose(_ pigment: Pigment) { selection = pigment }
}

private struct Dot<Fill: ShapeStyle>: View {
    let fill: Fill
    let isSelected: Bool

    var body: some View {
        Circle().fill(fill)
            .overlay { Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5) }
            .frame(width: 18, height: 18)
            .padding(3)
            .overlay { if isSelected { Circle().strokeBorder(.primary, lineWidth: 2) } }
            .contentShape(.circle)
    }
}

/// Three exact ways: type it, take it from the screen, or the colour window of macOS.
struct ExactColour: View {
    let pigment: Pigment
    let choose: (Pigment) -> Void
    let close: () -> Void
    @State private var text = ""
    @FocusState private var isTyping: Bool

    private var typed: Pigment? { Pigment(typed: text) }

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill((typed ?? pigment).color)
                .overlay { RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.black.opacity(0.18), lineWidth: 0.5) }
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            TextField("Hex", text: $text, prompt: Text(verbatim: "#FF6B2C"))
                .textFieldStyle(.roundedBorder)
                .font(.body.monospaced())
                .frame(width: 96)
                .focused($isTyping)
                .accessibilityLabel("Colour as hex")
                .help("Also understands rgb() and hsl()")
                // Only a finished colour, so half of one never flashes through the preview.
                .onSubmit { if let typed { choose(typed); close() } else { NSSound.beep() } }
            Button("Pick from the screen", systemImage: "eyedropper", action: pickFromScreen).labelStyle(.iconOnly).help("Pick from the screen")
            Button("Show Colours…") { ColourPanel.shared.open(pigment.color, change: choose); close() }
        }
        .padding(12)
        .onAppear {
            text = pigment.hex
            isTyping = true
        }
    }

    private func pickFromScreen() {
        close()
        ColorPicker.systemSampler { [choose] color in color.map { choose(Pigment(Color(nsColor: $0))) } }
    }
}

/// The colour window of macOS. There is one for every app, so it changes one thing at a time and closes with the row it belongs to.
@MainActor
final class ColourPanel: NSObject {
    static let shared = ColourPanel()
    private var change: ((Pigment) -> Void)?

    func open(_ color: Color, change: @escaping (Pigment) -> Void) {
        let panel = NSColorPanel.shared
        // Setting the colour already reports one, which would replace the choice that is there.
        self.change = nil
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = NSColor(color)
        panel.setTarget(self)
        panel.setAction(#selector(changed))
        self.change = change
        panel.orderFront(nil)
    }

    func close() {
        guard change != nil else { return }
        change = nil
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.orderOut(nil)
    }

    @objc private func changed(_ panel: NSColorPanel) { change?(Pigment(Color(nsColor: panel.color))) }
}
