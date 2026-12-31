import AppKit
import EventKit

/// Something macOS asks about before a component can work.
enum WelcomePermission: String, CaseIterable, Identifiable {
    case calendar, reminders, accessibility, camera, screen

    enum Status: Equatable { case notAsked, granted, denied }

    var id: String { rawValue }

    static func needed(by values: PreferenceValues) -> [WelcomePermission] {
        let used = values.inUse
        return allCases.filter {
            switch $0 {
            case .calendar: used.contains(.calendar)
            case .reminders: used.contains(.tasks)
            case .accessibility: used.contains(.windows) || pastes(values) || values.replacesSystemAlerts
            case .camera: used.contains(.mirror)
            case .screen: used.contains(.capture)
            }
        }
    }

    private static func pastes(_ values: PreferenceValues) -> Bool { values.inUse.contains(.clipboard) && values.pastesDirectly }

    var title: String {
        switch self {
        case .calendar: "Calendar"
        case .reminders: "Reminders"
        case .accessibility: AppAccess.system.name
        case .camera: "Camera"
        case .screen: CaptureAccess.name
        }
    }

    var symbol: String {
        switch self {
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .accessibility: "accessibility"
        case .camera: "web.camera.fill"
        case .screen: ActivityID.capture.symbol
        }
    }

    /// What it is for, then what happens without it. After a question that did not help, what to do.
    func reason(for values: PreferenceValues, status: Status = .notAsked) -> String {
        switch self {
        case .accessibility where status == .denied: AppAccess.system.howTo
        case .screen where status == .denied: "Turn on jpy in the list that opens, then open jpy again. Already on? Remove it there with −, then add it again."
        case .screen: "Grabs text and pictures from your screen, only when you ask for it. Capture cannot work without it."
        case .calendar: "Shows your events and adds the ones you type. Without it, Calendar stays empty."
        case .reminders: "Shows today's reminders and ticks them off. You can use \(ActivityID.tasks.connectors.filter { $0.tasks != nil }.map(\.title).spokenList(.or)) instead."
        case .camera: "Mirror shows your picture. The camera is on only while you look at it."
        case .accessibility where values.replacesSystemAlerts: "Shows volume and brightness in the notch instead of the ones macOS shows. Without it, you see both."
        case .accessibility:
            switch (values.inUse.contains(.windows), Self.pastes(values)) {
            case (true, true): "Moves windows, and pastes a copy where you are typing. Without it, jpy only copies."
            case (true, false): "Moves and resizes the window in front. Windows cannot work without it."
            default: "Pastes a copy right where you are typing. Without it, jpy copies and you paste."
            }
        }
    }

    var settingsPage: URL {
        let page: String
        switch self {
        case .calendar: page = "Privacy_Calendars"
        case .reminders: page = "Privacy_Reminders"
        case .accessibility: return AppAccess.system.settingsPage
        case .camera: page = "Privacy_Camera"
        case .screen: return CaptureAccess.settingsPage
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(page)")!
    }
}

/// Reads and asks. Asking happens only from a button.
@MainActor
struct WelcomeAccess {
    var status: (WelcomePermission) -> WelcomePermission.Status
    var request: (WelcomePermission) async -> Void

    /// Goes through the models, so a tile fills as soon as its permission is there.
    static func live(_ services: Services) -> WelcomeAccess {
        WelcomeAccess { permission in
            switch permission {
            case .calendar: status(EKEventStore.authorizationStatus(for: .event))
            case .reminders: status(EKEventStore.authorizationStatus(for: .reminder))
            case .accessibility: isEnough(AppAccess.system.reach, for: services.preferences.values) ? .granted : .notAsked
            case .camera:
                switch CameraAccess.system.status() {
                case .authorized: .granted
                case .notDetermined: .notAsked
                default: .denied
                }
            case .screen: CaptureAccess.system.isGranted() ? .granted : .notAsked
            }
        } request: { permission in
            switch permission {
            case .calendar: services.calendar.requestAccess()
            case .reminders: await services.tasks.requestAccess()
            case .accessibility: services.windows.requestAccess()
            case .camera: _ = await CameraAccess.system.request()
            case .screen: CaptureAccess.system.ask()
            }
        }
    }

    /// The keys for volume and brightness belong to no app, so some apps are not enough.
    static func isEnough(_ reach: AppAccess.Reach, for values: PreferenceValues) -> Bool {
        values.replacesSystemAlerts ? reach == .everyApp : reach != .nothing
    }

    /// Answers without macOS.
    static func sample(_ answers: [WelcomePermission: WelcomePermission.Status] = [:]) -> WelcomeAccess {
        WelcomeAccess { answers[$0] ?? .notAsked } request: { _ in }
    }

    /// Add-only calendar access can still be raised with the same question.
    private static func status(_ status: EKAuthorizationStatus) -> WelcomePermission.Status {
        switch status {
        case .fullAccess: .granted
        case .notDetermined, .writeOnly: .notAsked
        default: .denied
        }
    }
}
