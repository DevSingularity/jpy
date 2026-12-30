import AppKit
import Observation
import SwiftUI

struct NotchMetrics: Equatable {
    var notchWidth: CGFloat
    var height: CGFloat
    var hasNotch: Bool
    /// A pill just below the edge. Never next to a camera.
    var isFloating = false
    /// Only a line at the edge while there is nothing to show. Never next to a camera.
    var tucksAway = false
    /// Decides how wide a text is.
    var letters = AppearanceOptions.Letters.rounded

    static let sample = NotchMetrics(notchWidth: 180, height: 32, hasNotch: true)
}

@MainActor @Observable
final class NotchState {
    enum Phase { case closed, open }
    /// Keyboard-first screens that replace the pages.
    enum Tall { case quick, clipboard }

    var phase = Phase.closed
    var pageIndex = 0
    /// Set when one activity takes over the panel, such as from a header shortcut.
    var solo: ActivityID?
    var tall: Tall?
    /// Counts the openings, so Search opened again while it still fades is a new one and not the old one with its text.
    var visit = 0
    /// What the panel had on it when it closed. It fades with that, instead of making a page nobody asked for.
    private var left: (tall: Tall?, solo: ActivityID?) = (nil, nil)
    var isDropTarget = false
    /// The display whose closed island has grown for a file that is near.
    var landing: CGDirectDisplayID?
    /// The display that shows the open panel. The others keep the closed island.
    var openDisplay: CGDirectDisplayID?
    var metrics = NotchMetrics.sample
    /// For the offer of Mirror before a call.
    var hasFreeCamera = false
    /// Above zero while a menu, picker or share sheet must keep the panel open.
    var holds = 0

    /// What is drawn, also while the panel fades away.
    var shown: (tall: Tall?, solo: ActivityID?) { phase == .open ? (tall, solo) : left }

    func close() {
        left = (tall, solo)
        phase = .closed
        solo = nil
        tall = nil
        isDropTarget = false
    }
}

/// Where one island hangs. The size of the notch differs per display.
@MainActor @Observable
final class IslandPlace {
    let display: CGDirectDisplayID
    var metrics: NotchMetrics
    /// Behind a full screen app, or in front of it for a call or a timer.
    var showsOnlyAlerts = false
    @ObservationIgnored var onLayout: (NotchLayout) -> Void = { _ in }

    init(display: CGDirectDisplayID, metrics: NotchMetrics) {
        (self.display, self.metrics) = (display, metrics)
    }
}

/// The one thing to do about what the closed island shows.
struct ClosedOffer {
    var title: String
    var label: String
    var tint: Color
    var width: CGFloat = 48
    var action: @MainActor () -> Void
}

/// Pure geometry for every state, shared by the view and the window.
struct NotchLayout: Equatable {
    var size: CGSize
    var flare: CGFloat
    var radius: CGFloat
    var wing: CGFloat
    var hasBubble: Bool
    /// Everything sits left of the camera, so menu bar icons on the right stay free.
    var isOneSided = false
    var hasJoin = false
    /// The button and the room around it.
    var joinWidth: CGFloat = 60
    /// Room between the edge of the screen and a floating island. It belongs to the island, so throwing the pointer at the edge still hits.
    var lift: CGFloat = 0

    var isFloating: Bool { lift > 0 }

    static let floatingLift: CGFloat = 6
    /// Thick enough to find. The pointer stops at the edge anyway, so it is as easy to hit as the whole island.
    static let tuckedHeight: CGFloat = 3
    static let bubbleGap: CGFloat = 6
    /// Fits a bar that can be read beside its number.
    private static let levelWing: CGFloat = 96

    static func headerHeight(_ metrics: NotchMetrics) -> CGFloat { max(metrics.height, 32) + 6 }

    static func open(_ metrics: NotchMetrics, isTall: Bool = false) -> NotchLayout {
        let flare: CGFloat = metrics.isFloating ? 0 : 12
        return NotchLayout(
            size: CGSize(width: Theme.panelWidth + flare * 2,
                         height: headerHeight(metrics) + (isTall ? Theme.tallContentHeight : Theme.contentHeight) + Theme.margin),
            flare: flare, radius: Theme.panelRadius, wing: 0, hasBubble: false, lift: metrics.isFloating ? floatingLift : 0)
    }

    static func closed(_ metrics: NotchMetrics, items: [CompactItem], hud: HUDEvent?, isOneSided: Bool = false, hasJoin: Bool = false, joinWidth: CGFloat = 60) -> NotchLayout {
        let radius = metrics.height * (metrics.isFloating ? 0.5 : 0.42)
        func textWidth(_ text: String) -> CGFloat { Self.textWidth(text, metrics.letters) }
        // A percentage goes over and under ten all day, and the whole notch would move along.
        func steadyWidth(_ text: String) -> CGFloat { textWidth(text.hasSuffix("%") && text.filter(\.isNumber).count == 1 ? "0" + text : text) }
        if let hud {
            let symbol = metrics.height + (hud.leading.map { textWidth($0) - 8 } ?? 4)
            return withWings(max(symbol, hud.level == nil ? textWidth(hud.text) : levelWing), metrics, radius)
        }
        guard let first = items.first else {
            if metrics.tucksAway { return NotchLayout(size: CGSize(width: metrics.notchWidth, height: tuckedHeight), flare: 0, radius: tuckedHeight / 2, wing: 0, hasBubble: false) }
            return NotchLayout(size: CGSize(width: metrics.notchWidth, height: metrics.height),
                               flare: 0, radius: metrics.isFloating ? radius : min(radius, 10), wing: 0, hasBubble: false, lift: metrics.isFloating ? floatingLift : 0)
        }
        let join = hasJoin ? joinWidth : 0
        if isOneSided {
            return withWings(steadyWidth(first.text) + (hasJoin ? joinWidth - 8 : metrics.height), metrics, radius, isOneSided: true, hasJoin: hasJoin, joinWidth: joinWidth)
        }
        let wing = max(metrics.height + 4, steadyWidth(first.text) + join, first.leading.map { steadyWidth($0) } ?? 0)
        return withWings(wing, metrics, radius, hasBubble: items.count > 1, hasJoin: hasJoin, joinWidth: joinWidth)
    }

    /// Room to drop a file, below the camera if there is one and a little to its sides. Lower, it would cover the tabs of the window under it.
    static func landing(_ metrics: NotchMetrics) -> NotchLayout {
        let flare: CGFloat = metrics.isFloating ? 0 : 8
        return NotchLayout(size: CGSize(width: metrics.notchWidth + 64 + flare * 2, height: metrics.height + (metrics.hasNotch ? 30 : 20)), flare: flare, radius: 18, wing: 0, hasBubble: false,
                           lift: metrics.isFloating ? floatingLift : 0)
    }

    private static func withWings(_ wing: CGFloat, _ metrics: NotchMetrics, _ radius: CGFloat,
                                  hasBubble: Bool = false, isOneSided: Bool = false, hasJoin: Bool = false, joinWidth: CGFloat = 60) -> NotchLayout {
        let flare: CGFloat = 6
        return NotchLayout(size: CGSize(width: metrics.notchWidth + wing * (isOneSided ? 1 : 2) + flare * 2, height: metrics.height),
                           flare: flare, radius: radius, wing: wing, hasBubble: hasBubble, isOneSided: isOneSided, hasJoin: hasJoin, joinWidth: joinWidth,
                           lift: metrics.isFloating ? floatingLift : 0)
    }

    private static let fonts: [AppearanceOptions.Letters: NSFont] = Dictionary(uniqueKeysWithValues: AppearanceOptions.Letters.allCases.map { letters in
        let base = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        return (letters, base.fontDescriptor.withDesign(letters.system).flatMap { NSFont(descriptor: $0, size: 13) } ?? base)
    })

    /// The text with room on both sides.
    private static func textWidth(_ text: String, _ letters: AppearanceOptions.Letters) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: fonts[letters] as Any]).width) + 16
    }

    /// How far the middle of the island sits from the camera.
    var shift: CGFloat { isOneSided ? -wing / 2 : 0 }

    /// Window size: the island and its detached bubble, nothing else, so clicks beside them reach the menu bar.
    var windowSize: CGSize {
        CGSize(width: size.width + (hasBubble ? size.height + Self.bubbleGap : 0), height: size.height + lift)
    }

    /// In screen coordinates, on whole points so edges stay sharp.
    func windowFrame(on display: NotchDisplay) -> CGRect {
        CGRect(origin: CGPoint(x: (display.axis + shift - size.width / 2).rounded(), y: display.frame.maxY - size.height - lift), size: windowSize)
    }

    func islandFrame(on display: NotchDisplay) -> CGRect { CGRect(origin: windowFrame(on: display).origin, size: CGSize(width: size.width, height: size.height + lift)) }

    /// As tall as the island, so the button can be hit by throwing the pointer at the edge.
    func joinFrame(on display: NotchDisplay) -> CGRect? {
        guard hasJoin else { return nil }
        let island = islandFrame(on: display), end = isOneSided ? island.minX + flare + wing : island.maxX - flare
        return CGRect(x: end - joinWidth, y: island.minY, width: joinWidth, height: island.height)
    }
}

extension Services {
    /// Without a place this is the one island of a preview.
    func isOpen(at place: IslandPlace?) -> Bool {
        state.phase == .open && (place == nil || place?.display == state.openDisplay)
    }

    func isLanding(at place: IslandPlace?) -> Bool {
        guard state.phase == .closed, let landing = state.landing else { return false }
        return place == nil || place?.display == landing
    }

    func layout(at place: IslandPlace? = nil) -> NotchLayout {
        let metrics = place?.metrics ?? state.metrics
        guard !isOpen(at: place) else { return .open(metrics, isTall: state.tall != nil) }
        guard !isLanding(at: place) else { return .landing(metrics) }
        let closed = whileClosed(at: place)
        return .closed(metrics, items: closed.items, hud: closed.hud, isOneSided: preferences.values.keepsRightSideFree,
                       hasJoin: closed.offer != nil, joinWidth: (closed.offer?.width ?? 48) + 12)
    }

    /// The button beside the camera, for what the closed island shows first.
    func offer(in items: [CompactItem]) -> ClosedOffer? {
        guard visibleHUD == nil else { return nil }
        switch items.first?.activity {
        case .calendar:
            return calendar.startingCall.map { [calendar] call in
                ClosedOffer(title: "Join", label: "Join the call", tint: Theme.red) { calendar.join(call) }
            } ?? mirrorOffer
        case .timer:
            return timer.nextRound.map { [timer] next in
                next.isFocus ? ClosedOffer(title: "Focus", label: "Start the next focus round", tint: Theme.orange, action: timer.startFocus)
                    : ClosedOffer(title: "Break", label: "Start the break", tint: Theme.orange, action: timer.startBreak)
            }
        default: return nil
        }
    }

    var currentPage: Page {
        let pages = preferences.values.pages
        return pages[min(max(state.pageIndex, 0), pages.count - 1)]
    }

    var hidesFromCapture: Bool {
        guard state.phase == .open, state.tall == nil, preferences.values.prompterOptions.hidesFromScreenSharing else { return false }
        return state.solo.map { $0 == .prompter } ?? (currentPage.left == .prompter || currentPage.right == .prompter)
    }

    /// What someone who reaches for the closed island wants to see. nil keeps the last page, as beside a reading that is always there.
    func activityToOpen(onBubble: Bool = false, at place: IslandPlace? = nil) -> ActivityID? {
        let closed = whileClosed(at: place), items = closed.items
        guard closed.hud == nil else { return nil }
        if onBubble { return items.dropFirst().first?.activity }
        return items.first.flatMap { $0.needsAttention || $0.activity.isLive ? $0.activity : nil }
    }

    /// Goes to the page with this component, or shows it alone when it is on none.
    func present(_ activity: ActivityID) {
        guard currentPage.left != activity, currentPage.right != activity else { return state.solo = nil }
        guard let index = preferences.values.pages.firstIndex(where: { $0.left == activity || $0.right == activity }) else { return state.solo = activity }
        select(page: index)
    }

    /// Moves relative to the page on screen, which can differ from `pageIndex` after pages are removed.
    func step(by offset: Int) {
        select(page: min(max(state.pageIndex, 0), preferences.values.pages.count - 1) + offset)
    }

    func select(page index: Int) {
        guard preferences.values.pages.indices.contains(index) else { return }
        state.solo = nil
        state.tall = nil
        state.pageIndex = index
    }
}
