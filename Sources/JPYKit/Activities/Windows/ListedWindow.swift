import CoreGraphics
import Foundation

/// A window as macOS lists it, from front to back. Places and owners only, which needs no permission.
struct ListedWindow: Equatable {
    /// Smaller ones are palettes and pop-ups.
    static let smallest = CGSize(width: 200, height: 150)

    var pid: pid_t
    var frame: CGRect

    static func onScreen() -> [ListedWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID] as? pid_t, pid != getpid(), info[kCGWindowLayer] as? Int == 0, (info[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return ListedWindow(pid: pid, frame: frame)
        }
    }

    /// The windows that can stand beside the front one, nearest first.
    static func behind(_ front: ListedWindow, in list: [ListedWindow], display: Int, of displays: [DisplayArea]) -> [ListedWindow] {
        let own = list.firstIndex { $0.pid == front.pid && WindowGeometry.isClose($0.frame, front.frame, tolerance: 2) }
        return list.enumerated().filter { index, window in
            index != own && window.frame.width >= smallest.width && window.frame.height >= smallest.height
                && WindowGeometry.display(for: window.frame, in: displays) == display
        }.map(\.element)
    }
}
