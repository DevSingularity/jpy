import Foundation

enum PageSide { case left, right }

/// A place in the picture of the notch.
enum BoardSpot: Hashable {
    case half(Page.ID, PageSide), newPage, header(Int), closed(Int), tray
}

/// What is being dragged. A component remembers where it was picked up.
enum BoardItem: Hashable {
    case component(ActivityID, from: BoardSpot?), page(Page.ID)
}

/// The rules of arranging. The mouse, menus and VoiceOver all end up here.
extension PreferenceValues {
    private var onPages: [ActivityID] { pages.flatMap { [$0.left, $0.right].compactMap { $0 } } }

    func activity(at spot: BoardSpot) -> ActivityID? {
        switch spot {
        case .half(let id, let side): pages.first { $0.id == id }.flatMap { side == .left ? $0.left : $0.right }
        case .header(let index): pinned.indices.contains(index) ? pinned[index] : nil
        case .closed(let index): compactOrder.indices.contains(index) ? compactOrder[index] : nil
        case .newPage, .tray: nil
        }
    }

    func accepts(_ item: BoardItem, at spot: BoardSpot) -> Bool {
        switch (item, spot) {
        case (.page(let id), .half(let target, _)): id != target && pages.contains { $0.id == id }
        case (.page(let id), .newPage): pages.last?.id != id
        case (.page, .tray): pages.count > 1
        case (.page, _): false
        case (.component(let activity, _), .half): self.activity(at: spot) != activity
        case (.component(let activity, _), .newPage):
            // Moving the only one of a page makes room for the new page.
            !pages.contains { $0.left == activity && $0.right == nil } && pages.count < Self.pageLimit
        case (.component(let activity, _), .header): self.activity(at: spot) != activity
        case (.component(let activity, _), .closed): ActivityID.closedChoices.contains(activity) && self.activity(at: spot) != activity
        case (.component(let activity, let origin), .tray):
            switch origin {
            case .half: Set(onPages) != [activity]
            case .header, .closed: true
            default: false
            }
        }
    }

    mutating func drop(_ item: BoardItem, at spot: BoardSpot) {
        guard accepts(item, at: spot) else { return }
        switch (item, spot) {
        case (.page(let id), .half(let target, _)): movePage(id, to: target)
        case (.page(let id), .newPage): movePage(id, to: pages.last?.id)
        case (.page(let id), .tray): pages.removeAll { $0.id == id }
        case (.component(let activity, _), .half(let id, let side)): put(activity, on: id, side)
        case (.component(let activity, _), .newPage):
            liftOffPages(activity)
            pages.append(Page(left: activity, right: nil))
        case (.component(let activity, _), .header(let index)): Self.place(activity, at: index, in: &pinned, limit: Self.headerLimit)
        case (.component(let activity, _), .closed(let index)): Self.place(activity, at: index, in: &compactOrder, limit: Self.closedLimit)
        case (.component(let activity, let origin), .tray):
            switch origin {
            case .half: liftOffPages(activity)
            case .header: pinned.removeAll { $0 == activity }
            case .closed: compactOrder.removeAll { $0 == activity }
            default: break
            }
        default: break
        }
    }

    /// Moves one step. For menus and the keyboard.
    mutating func shiftPage(_ id: Page.ID, by offset: Int) {
        guard let index = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index + offset) else { return }
        pages.swapAt(index, index + offset)
    }

    mutating func swapHalves(_ id: Page.ID) {
        guard let index = pages.firstIndex(where: { $0.id == id }), let right = pages[index].right else { return }
        (pages[index].left, pages[index].right) = (right, pages[index].left)
    }

    /// Gives a component the page it shares.
    mutating func useWholePage(_ id: Page.ID, for side: PageSide) {
        guard let index = pages.firstIndex(where: { $0.id == id }), let right = pages[index].right else { return }
        if side == .right { pages[index].left = right }
        pages[index].right = nil
    }

    private mutating func put(_ activity: ActivityID, on id: Page.ID, _ side: PageSide) {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return }
        // Within one page the two trade places.
        if pages[index].left == activity || pages[index].right == activity { return swapHalves(id) }
        if let right = pages[index].right {
            let replaced = side == .left ? pages[index].left : right
            // From another page they trade places. From the tray the old one goes back there.
            for other in pages.indices where other != index {
                if pages[other].left == activity { pages[other].left = replaced }
                if pages[other].right == activity { pages[other].right = replaced }
            }
            if side == .left { pages[index].left = activity } else { pages[index].right = activity }
        } else {
            let resident = pages[index].left
            pages[index] = side == .left ? Page(id: id, left: activity, right: resident) : Page(id: id, left: resident, right: activity)
            liftOffPages(activity, except: id)
        }
    }

    private mutating func liftOffPages(_ activity: ActivityID, except id: Page.ID? = nil) {
        pages = pages.compactMap { page in
            guard page.id != id else { return page }
            if page.right == activity { return Page(id: page.id, left: page.left, right: nil) }
            guard page.left == activity else { return page }
            return page.right.map { Page(id: page.id, left: $0, right: nil) }
        }
    }

    private mutating func movePage(_ id: Page.ID, to target: Page.ID?) {
        guard let from = pages.firstIndex(where: { $0.id == id }), let to = pages.firstIndex(where: { $0.id == target }) else { return }
        pages.insert(pages.remove(at: from), at: to)
    }

    /// Reorders one that is there already. A new one goes in between, or takes the place when all are taken.
    private static func place(_ activity: ActivityID, at index: Int, in list: inout [ActivityID], limit: Int) {
        if let old = list.firstIndex(of: activity) {
            list.insert(list.remove(at: old), at: min(index, list.count))
        } else if list.count < limit {
            list.insert(activity, at: min(index, list.count))
        } else if list.indices.contains(index) {
            list[index] = activity
        }
    }
}
