import Observation
import SwiftUI

struct NotchMetrics: Equatable {
    var notchWidth: CGFloat
    var height: CGFloat
    var hasNotch: Bool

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
    var isDropTarget = false
    var metrics = NotchMetrics.sample
    /// Above zero while a menu, picker or share sheet must keep the panel open.
    var holds = 0
}

/// Pure geometry for every state, shared by the view and the window.
struct NotchLayout: Equatable {
    var size: CGSize
    var flare: CGFloat
    var radius: CGFloat
    var wing: CGFloat
    var hasBubble: Bool

    static let bubbleGap: CGFloat = 6

    static func headerHeight(_ metrics: NotchMetrics) -> CGFloat { max(metrics.height, 32) + 6 }

    static func open(_ metrics: NotchMetrics, isTall: Bool = false) -> NotchLayout {
        let flare: CGFloat = 12
        return NotchLayout(
            size: CGSize(width: Theme.panelWidth + flare * 2,
                         height: headerHeight(metrics) + (isTall ? Theme.tallContentHeight : Theme.contentHeight) + Theme.margin),
            flare: flare, radius: Theme.panelRadius, wing: 0, hasBubble: false)
    }

    static func closed(_ metrics: NotchMetrics, items: [CompactItem], hud: HUDEvent?) -> NotchLayout {
        let radius = metrics.height * 0.42
        if let hud { return withWings(hud.level == nil ? 40 + CGFloat(hud.text.count) * 8 : 116, metrics, radius, bubble: false) }
        guard let first = items.first else {
            return NotchLayout(size: CGSize(width: metrics.notchWidth, height: metrics.height),
                               flare: 0, radius: min(radius, 10), wing: 0, hasBubble: false)
        }
        return withWings(max(metrics.height + 4, 20 + CGFloat(max(first.text.count, first.leading?.count ?? 0)) * 8), metrics, radius, bubble: items.count > 1)
    }

    private static func withWings(_ wing: CGFloat, _ metrics: NotchMetrics, _ radius: CGFloat, bubble: Bool) -> NotchLayout {
        let flare: CGFloat = 6
        return NotchLayout(size: CGSize(width: metrics.notchWidth + (wing + flare) * 2, height: metrics.height),
                           flare: flare, radius: radius, wing: wing, hasBubble: bubble)
    }

    /// Window size: the island, plus the detached bubble mirrored on both sides to stay centred.
    var windowSize: CGSize {
        CGSize(width: size.width + (hasBubble ? (size.height + Self.bubbleGap) * 2 : 0), height: size.height)
    }
}

extension Services {
    var layout: NotchLayout {
        state.phase == .open
            ? .open(state.metrics, isTall: state.tall != nil)
            : .closed(state.metrics, items: compactItems, hud: visibleHUD)
    }

    var currentPage: Page {
        let pages = preferences.values.pages
        return pages[min(max(state.pageIndex, 0), pages.count - 1)]
    }

    var hidesFromCapture: Bool {
        guard state.phase == .open, state.tall == nil, preferences.values.prompterOptions.hidesFromScreenSharing else { return false }
        return state.solo.map { $0 == .prompter } ?? (currentPage.left == .prompter || currentPage.right == .prompter)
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
