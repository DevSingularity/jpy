/// What people can change about Tools. Every value needs a default.
struct ToolsOptions: Codable, Equatable {
    enum Tool: Hashable, Codable, CaseIterable, Identifiable, RawRepresentable {
        case awake, color, microphone, output, disks, plainText, darkMode, desktopIcons, keyboard
        /// One of the Shortcuts app, by its identifier.
        case shortcut(String)

        /// Those of jpy itself.
        static let allCases: [Tool] = [.awake, .color, .microphone, .output, .disks, .plainText, .darkMode, .desktopIcons, .keyboard]
        static let shortcutPrefix = "shortcut:"

        init?(rawValue: String) {
            if rawValue.hasPrefix(Self.shortcutPrefix) {
                let id = String(rawValue.dropFirst(Self.shortcutPrefix.count))
                guard AppleShortcut.isID(id) else { return nil }
                self = .shortcut(id)
            } else {
                guard let tool = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
                self = tool
            }
        }

        var rawValue: String {
            switch self {
            case .awake: "awake"
            case .color: "color"
            case .microphone: "microphone"
            case .output: "output"
            case .disks: "disks"
            case .plainText: "plainText"
            case .darkMode: "darkMode"
            case .desktopIcons: "desktopIcons"
            case .keyboard: "keyboard"
            case .shortcut(let id): Self.shortcutPrefix + id
            }
        }

        var id: Self { self }

        var title: String {
            switch self {
            case .awake: "Keep awake"
            case .color: "Pick a colour"
            case .microphone: "Microphone"
            case .output: "Sound output"
            case .disks: "Eject disks"
            case .plainText: "Plain text"
            case .darkMode: "Dark mode"
            case .desktopIcons: "Hide desktop icons"
            case .keyboard: "Lock the keyboard"
            case .shortcut: "Shortcut"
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
            case .darkMode: SwitchLabels.darkMode.symbol
            case .desktopIcons: SwitchLabels.desktopIcons.symbol
            case .keyboard: "keyboard.fill"
            case .shortcut: AppleShortcut.symbol
            }
        }
    }

    /// Rows that fit on half a page.
    static let halfLimit = 3
    /// And on a whole one.
    static let limit = 6
    static let batteryFloors = [0, 5, 10, 20, 30, 50]

    /// Shown, in this order.
    var tools: [Tool] = [.awake, .color, .microphone]
    /// The names of the shortcuts among them, as they were when the list was last read.
    var shortcuts: [AppleShortcut] = []
    var awakeSpan = KeepAwake.Span.hour
    /// Percent at which keep awake gives up. Zero means never.
    var batteryFloor = 10
    /// Off for downloads and long renders, which go on while nobody is there.
    var sleepsWhileLocked = false
}

extension ToolsOptions {
    /// What fits. A saved or shared list can be longer.
    var shown: [Tool] { Array(tools.prefix(Self.limit)) }

    /// Never empty, so the tile always has something to offer, and never more than fits.
    mutating func set(_ tool: Tool, shown: Bool) {
        if shown, !tools.contains(tool), tools.count < Self.limit { tools.append(tool) }
        if !shown, tools.count > 1 { tools.removeAll { $0 == tool } }
        shortcuts.removeAll { !tools.contains(.shortcut($0.id)) }
    }

    mutating func add(_ shortcut: AppleShortcut) {
        shortcuts.append(shortcut)
        set(.shortcut(shortcut.id), shown: true)
    }

    /// nil for a tool of jpy itself.
    func shortcut(_ tool: Tool) -> AppleShortcut? {
        guard case .shortcut(let id) = tool else { return nil }
        return shortcuts.first { $0.id == id } ?? AppleShortcut(id: id, name: tool.title)
    }

    func title(_ tool: Tool) -> String { shortcut(tool)?.name ?? tool.title }

    mutating func move(_ tool: Tool, by offset: Int) {
        guard let index = tools.firstIndex(of: tool), tools.indices.contains(index + offset) else { return }
        tools.swapAt(index, index + offset)
    }
}
