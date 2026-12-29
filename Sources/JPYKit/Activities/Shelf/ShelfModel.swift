import Foundation
import Observation
import AppKit
@MainActor @Observable
final class ShelfModel: ActivityModel {
    var compact: CompactItem? { nil }
    func start() {}
    func setVisible(_ visible: Bool) {}
    func loadDemo() {}

    /// Returns false when nothing on the pasteboard can be kept.
    func accept(_ pasteboard: NSPasteboard) -> Bool { false }
}
