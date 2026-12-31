import CryptoKit
import Foundation

/// One display when a scene was saved, or as it is now.
struct SceneDisplay: Codable, Equatable, Sendable {
    /// Stays the same each time this display is connected.
    var id: String
    var name: String
    var isBuiltIn: Bool
    var frame: CGRect
    var usable: CGRect

    var area: DisplayArea { DisplayArea(frame: frame, usable: usable) }
}

/// Where the open windows stand, saved with a name.
struct WindowScene: Codable, Identifiable, Equatable, Sendable {
    static let limit = 12
    static let nameLimit = 40
    static let windowLimit = 100

    struct Window: Codable, Equatable, Sendable {
        /// The bundle identifier, or the path of an app without one.
        var app: String
        /// Only good for telling two windows of one app apart. The title cannot be read from it.
        var mark: UInt16?
        var frame: CGRect
    }

    var id = UUID()
    var name: String
    var displays: [SceneDisplay]
    var windows: [Window]
    /// Comes back by itself when this one connects.
    var comesWith: SceneDisplay?

    var appCount: Int { Set(windows.map(\.app)).count }
    var summary: String { "\(Self.count(windows.count)) in \(appCount == 1 ? "1 app" : "\(appCount) apps")" }

    static func count(_ windows: Int) -> String { windows == 1 ? "1 window" : "\(windows) windows" }
    static func cleaned(_ name: String) -> String { UntrustedText.line(name, limit: nameLimit) ?? "Scene" }

    /// Titles are private, so this keeps 16 bits. Many titles share them, which makes a guess worth nothing.
    static func mark(_ title: String?, in scene: ID) -> UInt16? {
        guard let title, !title.isEmpty else { return nil }
        return SHA256.hash(data: Data("\(scene.uuidString)\n\(title)".utf8)).prefix(2).reduce(0) { $0 << 8 | UInt16($1) }
    }

    /// A damaged number would send a window anywhere.
    var isReasonable: Bool {
        let frames = windows.map(\.frame) + displays.flatMap { [$0.frame, $0.usable] }
        return !windows.isEmpty && !displays.isEmpty && frames.allSatisfy { frame in
            frame.width > 0 && frame.height > 0 && [frame.minX, frame.minY, frame.width, frame.height].allSatisfy { abs($0) < 100_000 }
        }
    }
}

extension WindowScene {
    func hasSameDisplays(as now: [SceneDisplay]) -> Bool { now.map(\.id) == displays.map(\.id) && now.map(\.area) == displays.map(\.area) }

    /// Where each window goes. With the same displays exactly where it stood, and otherwise in sight on one that is there.
    func places(on now: [SceneDisplay], gap: CGFloat = 0) -> [CGRect] {
        guard !now.isEmpty, !hasSameDisplays(as: now) else { return windows.map(\.frame) }
        let areas = displays.map(\.area), homes = homes(on: now)
        return windows.map { window in
            guard let index = WindowGeometry.display(for: window.frame, in: areas) else { return WindowGeometry.inside(window.frame, now[0].usable) }
            let old = displays[index], new = now[homes[index]]
            guard new.id == old.id, new.frame.size == old.frame.size else { return WindowGeometry.move(window.frame, from: old.area, to: new.area, gap: gap) }
            return WindowGeometry.inside(window.frame.offsetBy(dx: new.frame.minX - old.frame.minX, dy: new.frame.minY - old.frame.minY), new.usable)
        }
    }

    /// The same display, or else one that was not there then, or else the main one.
    private func homes(on now: [SceneDisplay]) -> [Int] {
        var strangers = now.indices.filter { index in !displays.contains { $0.id == now[index].id } }
        return displays.map { display in
            now.firstIndex { $0.id == display.id } ?? (strangers.isEmpty ? 0 : strangers.removeFirst())
        }
    }

    /// Which open window each saved one is, nil for one that is not there. Its title says most. Of several alike, one that
    /// already stands in the place stays there, and the rest go in order.
    func matches(in open: [Window], at places: [CGRect]) -> [Int?] {
        func isTitled(_ saved: Int, _ index: Int) -> Bool { windows[saved].mark != nil && windows[saved].mark == open[index].mark }
        func stands(_ saved: Int, _ index: Int) -> Bool { WindowGeometry.isClose(open[index].frame, places[saved], tolerance: 2) }
        let rules: [(Int, Int) -> Bool] = [{ isTitled($0, $1) && stands($0, $1) }, isTitled, stands, { _, _ in true }]
        var found = [Int?](repeating: nil, count: windows.count), free = Set(open.indices)
        for rule in rules {
            for saved in windows.indices where found[saved] == nil {
                guard let index = open.indices.first(where: { free.contains($0) && open[$0].app == windows[saved].app && rule(saved, $0) }) else { continue }
                found[saved] = index
                free.remove(index)
            }
        }
        return found
    }
}
