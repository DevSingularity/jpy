import Foundation

/// Where components show: on pages, in the header and while closed.
struct WelcomeLayout: Equatable {
    var pages: [Page]
    var pinned: [ActivityID]
    var compactOrder: [ActivityID]

    init(_ values: PreferenceValues) {
        (pages, pinned, compactOrder) = (values.pages, values.pinned, values.compactOrder)
    }

    func apply(to values: inout PreferenceValues) {
        (values.pages, values.pinned, values.compactOrder) = (pages, pinned, compactOrder)
    }

    /// Opened for a moment and put away again, so one click in the header beats a page to swipe to.
    static let quick: Set<ActivityID> = [.clipboard, .tools, .windows, .mirror]
    /// What deserves the closed notch most. Only a few fit.
    static let closed: [ActivityID] = [.timer, .calendar, .clocks, .agents, .tasks, .system, .weather, .tools]

    /// Pages follow the order of the choices. nil without one, which leaves everything as it was.
    init?(choosing chosen: [ActivityID], over values: PreferenceValues) {
        guard !chosen.isEmpty else { return nil }
        let ordered = chosen.reduce(into: [ActivityID]()) { found, next in
            if !found.contains(next) { found.append(next) }
        }
        let steady = ordered.filter { !Self.quick.contains($0) }
        var new = values
        new.pages = []
        (steady.isEmpty ? ordered : steady).forEach { new.add($0) }
        // A page that did not change keeps its identity, so it stays still on screen.
        new.pages = new.pages.map { page in values.pages.first { $0.left == page.left && $0.right == page.right } ?? page }
        new.pinned = ordered.filter { !new.isOnPage($0) }
        new.compactOrder = []
        Self.closed.filter(chosen.contains).prefix(PreferenceValues.closedLimit).reversed().forEach { new.setShowsWhileClosed($0, true) }
        self.init(new)
    }
}
