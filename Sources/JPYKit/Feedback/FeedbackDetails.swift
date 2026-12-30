import AppKit

/// What helps to find a bug and says nothing about the person: no names, places, accounts or anything they wrote.
struct FeedbackDetails: Equatable {
    struct Display: Equatable {
        var size: CGSize
        var hasCamera: Bool
    }

    var version: String
    var system: String
    var mac: String
    var displays: [Display]
    var look: String
    var components: [ActivityID]

    /// Exactly what is sent, so the panel can show it.
    var lines: [String] {
        [
            "jpy \(version)",
            "macOS \(system)",
            "Mac: \(mac)",
            "Displays: " + displays.map { "\(Int($0.size.width)) x \(Int($0.size.height))\($0.hasCamera ? " with a notch" : "")" }.joined(separator: ", "),
            "Look: \(look)",
            "Components: " + (components.isEmpty ? "none" : components.map(\.title).joined(separator: ", ")),
        ]
    }

    static let sample = FeedbackDetails(version: "0.1.0", system: "15.5 (Build 24F74)", mac: "Mac15,3", displays: [Display(size: CGSize(width: 1512, height: 982), hasCamera: true)],
                                        look: "Original", components: [.calendar, .weather, .timer, .system, .agents, .shelf, .mirror])

    @MainActor static func current(_ values: PreferenceValues) -> FeedbackDetails {
        FeedbackDetails(version: AppVersion.current?.description ?? "development",
                        system: ProcessInfo.processInfo.operatingSystemVersionString.replacing("Version ", with: ""),
                        mac: model, displays: NotchDisplay.connected().map { Display(size: $0.frame.size, hasCamera: $0.housing != nil) },
                        look: Look.allCases.first { $0.options == values.appearanceOptions }?.title ?? "Changed",
                        components: ActivityID.library.filter(values.inUse.contains))
    }

    /// The kind of Mac, such as Mac15,3. Not its name or serial number.
    private static var model: String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0 else { return "unknown" }
        var text = [CChar](repeating: 0, count: size)
        return sysctlbyname("hw.model", &text, &size, nil, 0) == 0 ? String(cString: text) : "unknown"
    }
}
