/// What people can change about Tools. Every value needs a default.
struct ToolsOptions: Codable, Equatable {
    enum Tool: String, Codable, CaseIterable, Identifiable {
        case awake, color, microphone, output, disks, plainText

        var id: Self { self }

        var title: String {
            switch self {
            case .awake: "Keep awake"
            case .color: "Pick a colour"
            case .microphone: "Mute the microphone"
            case .output: "Sound output"
            case .disks: "Eject disks"
            case .plainText: "Plain text"
            }
        }

        var symbol: String {
            switch self {
            case .awake: "cup.and.saucer.fill"
            case .color: "eyedropper"
            case .microphone: "mic.fill"
            case .output: "hifispeaker.fill"
            case .disks: "eject.fill"
            case .plainText: "textformat"
            }
        }
    }

    /// Rows that fit on half a page.
    static let halfLimit = 3
    static let batteryFloors = [0, 5, 10, 20, 30, 50]

    /// Shown, in this order.
    var tools: [Tool] = [.awake, .color, .microphone]
    var awakeSpan = KeepAwake.Span.hour
    /// Percent at which keep awake gives up. Zero means never.
    var batteryFloor = 10
}

extension ToolsOptions {
    /// Never empty, so the tile always has something to offer.
    mutating func set(_ tool: Tool, shown: Bool) {
        if shown, !tools.contains(tool) { tools.append(tool) }
        if !shown, tools.count > 1 { tools.removeAll { $0 == tool } }
    }

    mutating func move(_ tool: Tool, by offset: Int) {
        guard let index = tools.firstIndex(of: tool), tools.indices.contains(index + offset) else { return }
        tools.swapAt(index, index + offset)
    }
}
