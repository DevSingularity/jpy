import AppKit
import IOKit.pwr_mgt

/// What the closed island shows on one display.
struct ClosedContent {
    var hud: HUDEvent?
    var items: [CompactItem] = []
    var offer: ClosedOffer?
}

extension Services {
    func whileClosed(at place: IslandPlace? = nil) -> ClosedContent {
        if let lock = keyboardLockContent { return lock }
        if place?.showsOnlyAlerts == true { return fullscreenAlert ?? ClosedContent() }
        let items = compactItems
        return ClosedContent(hud: visibleHUD, items: items, offer: offer(in: items))
    }

    /// The few things worth coming back for. Never the title, because others may see a full screen.
    var fullscreenAlert: ClosedContent? {
        // The way out has to be there whatever people chose for alerts.
        if let lock = keyboardLockContent { return lock }
        guard preferences.values.showsAlertsInFullscreen else { return nil }
        if let call = calendar.startingCall, abs(call.start.timeIntervalSince(calendar.now)) <= NextEvent.headsUp {
            let wait = call.start.timeIntervalSince(calendar.now)
            return ClosedContent(items: [CompactItem(activity: .calendar, symbol: ActivityID.calendar.symbol, tint: Theme.red, text: NextEvent.wait(wait), spoken: NextEvent.spokenWait(wait))],
                                 offer: ClosedOffer(title: "Join", label: "Join the call", tint: Theme.red) { [calendar] in calendar.join(call) })
        }
        if let meeting = calendar.startingMeeting {
            let wait = meeting.start.timeIntervalSince(calendar.now)
            return ClosedContent(items: [CompactItem(activity: .calendar, symbol: ActivityID.calendar.symbol, tint: Theme.red, text: NextEvent.wait(wait), spoken: "A meeting \(NextEvent.spokenWait(wait))")],
                                 offer: ClosedOffer(title: "Dismiss", label: "Do not announce this meeting", tint: Theme.red, width: 62) { [calendar] in calendar.skip(meeting) })
        }
        guard timer.announcesEnd, preferences.values.showsWhileClosed(.timer) || isVisiting(.timer) else { return nil }
        return ClosedContent(items: [CompactItem(activity: .timer, symbol: "bell.fill", tint: Theme.orange, text: TimerFormat.clock(0), spoken: "Time is up")],
                             offer: ClosedOffer(title: "Dismiss", label: "Dismiss the timer", tint: Theme.orange, width: 62, action: timer.cancelTimer))
    }
}

/// Decides which full screen displays the closed island comes back on.
@MainActor
final class FullscreenAlerts {
    private(set) var shown: Set<CGDirectDisplayID> = []
    var isBusy: (CGDirectDisplayID) -> Bool = DisplayUse.isBusy
    private let services: Services
    private let filled: () -> Set<CGDirectDisplayID>
    private let onChange: () -> Void
    private var watch: ChoiceWatch<Bool>?
    private var looking: Task<Void, Never>?

    init(services: Services, filled: @escaping () -> Set<CGDirectDisplayID>, onChange: @escaping () -> Void) {
        (self.services, self.filled, self.onChange) = (services, filled, onChange)
    }

    func start() {
        watch = ChoiceWatch { [services] in services.fullscreenAlert != nil } onChange: { [weak self] _ in self?.look() }
    }

    var isLooking: Bool { looking != nil }

    /// Nothing announces that a film or a recording begins, so it looks every second, only for the minute or two an alert lasts.
    func look() {
        let wanted = services.fullscreenAlert == nil ? [] : filled(), now = services.tools.keyboard.isLocked ? wanted : wanted.filter { !isBusy($0) }
        if wanted.isEmpty {
            looking?.cancel()
            looking = nil
        } else if looking == nil {
            looking = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    if !Task.isCancelled { self?.look() }
                    if self == nil { return }
                }
            }
        }
        guard now != shown else { return }
        shown = now
        onChange()
    }
}

/// Whether others may be looking at a display, or somebody watches something on it. Asks for no permission.
enum DisplayUse {
    static func isBusy(_ display: CGDirectDisplayID) -> Bool {
        CGDisplayIsInMirrorSet(display) != 0 || isWatched() ?? true || isHeldAwake()
    }

    enum Audience { case nobody, unknown, others }

    /// Who may read what covers these displays. A call or slides on a second display cannot be told from a film, so with those it is not known.
    static func audience(of displays: [CGDirectDisplayID]) -> Audience {
        let isWatched = isWatched()
        if isWatched == true || displays.contains(where: { CGDisplayIsInMirrorSet($0) != 0 }) { return .others }
        return isWatched == nil || isHeldAwake() ? .unknown : .nobody
    }

    /// Recorded or shared. nil without an answer from macOS.
    private static func isWatched() -> Bool? { watcher?() }

    private typealias Watcher = @convention(c) () -> Bool
    private static let watcher: Watcher? = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
        .flatMap { dlsym($0, "SLSIsScreenWatcherPresent") }.map { unsafeBitCast($0, to: Watcher.self) }

    /// Films, slides and video calls do this. macOS does not say for which display.
    private static func isHeldAwake() -> Bool {
        var result: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&result) == kIOReturnSuccess, let holds = result?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return true }
        return isHeldAwake(by: holds, except: getpid())
    }

    /// Keep awake in jpy says nothing about what is on the display.
    static func isHeldAwake(by holds: [NSNumber: [[String: Any]]], except own: pid_t) -> Bool {
        holds.contains { pid, list in
            pid.int32Value != own && list.contains { hold in
                (hold[kIOPMAssertionLevelKey] as? Int ?? kIOPMAssertionLevelOn) != kIOPMAssertionLevelOff
                    && [kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep].contains(hold[kIOPMAssertionTypeKey] as? String)
            }
        }
    }
}
