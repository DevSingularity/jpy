import Foundation

/// A way to use the notch, ticked off once someone did it.
enum WelcomeGesture: CaseIterable, Identifiable {
    case open, pages, files, search, clipboard

    var id: Self { self }

    static func available(in values: PreferenceValues) -> [WelcomeGesture] {
        allCases.filter {
            switch $0 {
            case .open, .files: true
            case .pages: values.pages.count > 1
            case .search: values.quickShortcut != nil
            case .clipboard: values.clipboardShortcut != nil
            }
        }
    }

    /// What someone did, judged from how the island changed.
    static func performed(from old: Snapshot, to new: Snapshot) -> WelcomeGesture? {
        guard new.isOpen else { return nil }
        if new.isDropping { return old.isDropping ? nil : .files }
        if new.tall != old.tall, let tall = new.tall { return tall == .quick ? .search : .clipboard }
        if !old.isOpen { return new.tall == nil ? .open : nil }
        return new.page != old.page ? .pages : nil
    }

    struct Snapshot: Equatable {
        var isOpen: Bool
        var tall: NotchState.Tall?
        var page: Int
        var isDropping: Bool

        @MainActor init(_ state: NotchState) { self.init(isOpen: state.phase == .open, tall: state.tall, page: state.pageIndex, isDropping: state.isDropTarget) }

        init(isOpen: Bool, tall: NotchState.Tall? = nil, page: Int = 0, isDropping: Bool = false) {
            (self.isOpen, self.tall, self.page, self.isDropping) = (isOpen, tall, page, isDropping)
        }
    }
}
