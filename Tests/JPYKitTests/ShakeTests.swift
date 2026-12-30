import AppKit
import Testing
@testable import JPYKit

/// Paths as a hand makes them: a pointer that trembles, with an event every 12 milliseconds.
private struct Path {
    var points: [(point: CGPoint, time: TimeInterval)] = []
    private var end = CGPoint(x: 400, y: 400)
    private var time = 0.0
    private var tremble = SeededNumbers(state: 7)

    /// Eases in and out, as arms do.
    mutating func move(_ x: CGFloat, _ y: CGFloat, in seconds: TimeInterval) {
        let start = end, steps = max(1, Int(seconds / 0.012))
        for step in 1...steps {
            let share = (1 - cos(.pi * Double(step) / Double(steps))) / 2
            add(CGPoint(x: start.x + x * share, y: start.y + y * share), after: 0.012)
        }
        end = CGPoint(x: start.x + x, y: start.y + y)
    }

    /// `rate` is how often the hand returns to the same side each second.
    mutating func shake(width: CGFloat, rate: Double, angle: Double = 0, for seconds: TimeInterval = 1.4) {
        let side = CGSize(width: width * cos(angle), height: width * sin(angle)), half = 0.5 / rate
        for turn in 0..<Int(seconds / half) { move(turn.isMultiple(of: 2) ? side.width : -side.width, turn.isMultiple(of: 2) ? side.height : -side.height, in: half) }
    }

    mutating func rest(_ seconds: TimeInterval) { move(0, 0, in: seconds) }

    private mutating func add(_ point: CGPoint, after seconds: TimeInterval) {
        time += seconds
        points.append((CGPoint(x: point.x + .random(in: -2...2, using: &tremble), y: point.y + .random(in: -2...2, using: &tremble)), time))
    }

    /// When it counts as a shake. nil when it never does.
    var shakenAfter: TimeInterval? {
        var detector = ShakeDetector()
        return points.first { detector.add($0.point, at: $0.time) }?.time
    }

    static func made(_ make: (inout Path) -> Void) -> Path {
        var path = Path()
        make(&path)
        return path
    }
}

private struct SeededNumbers: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 31)
    }
}

@Suite struct ShakeTests {
    @Test(arguments: [2.5, 3, 4, 6], [60.0, 120, 300]) func aShakeIsNoticedWithinASecond(rate: Double, width: Double) throws {
        for angle in [0, 0.5, .pi / 2, 2.2] {
            let after = try #require(Path.made { $0.shake(width: width, rate: rate, angle: angle) }.shakenAfter, "\(rate) a second, \(width) wide, at \(angle)")
            #expect(after < 1.1)
        }
    }

    @Test func aShakeInTheMiddleOfADragIsNoticed() {
        #expect(Path.made { $0.move(700, 120, in: 0.8); $0.rest(0.4); $0.shake(width: 90, rate: 3.5) }.shakenAfter != nil)
    }

    @Test func ordinaryDraggingIsNotAShake() {
        let paths: [(String, Path)] = [
            ("straight across a large display", .made { $0.move(2400, -300, in: 0.5) }),
            ("too far, then back", .made { $0.move(900, 0, in: 0.4); $0.move(-120, 0, in: 0.2); $0.move(45, 0, in: 0.2) }),
            ("the wrong folder twice", .made { $0.move(500, 200, in: 0.5); $0.move(-300, 0, in: 0.35); $0.move(260, 40, in: 0.35); $0.move(-90, 0, in: 0.3) }),
            ("looking up and down a list", .made { path in for _ in 0..<5 { path.move(0, -260, in: 0.6); path.move(0, 260, in: 0.6) } }),
            ("a trembling hand", .made { $0.shake(width: 18, rate: 7, for: 3) }),
            ("resting between turns", .made { path in for _ in 0..<4 { path.move(150, 0, in: 0.15); path.rest(0.3); path.move(-150, 0, in: 0.15); path.rest(0.3) } }),
            ("one slow circle", .made { path in for (x, y) in [(150.0, 80.0), (-80, 150), (-150, -80), (80, -150)] { path.move(x, y, in: 0.3) } }),
        ]
        for (name, path) in paths { #expect(path.shakenAfter == nil, "\(name)") }
    }
}

@MainActor @Suite struct ShelfDragTests {
    private final class Told { var drags: [ShelfDrag] = [] }

    private let told = Told()
    private let pasteboard = NSPasteboard.withUniqueName()

    private func watcher(_ opening: ShelfOpening) -> ShelfDragWatcher {
        ShelfDragWatcher(opening: opening, pasteboard: pasteboard) { [told] in told.drags.append($0) }
    }

    private func put(_ type: NSPasteboard.PasteboardType) {
        pasteboard.clearContents()
        pasteboard.setString("file:///tmp/a.txt", forType: type)
    }

    private func shake(_ watcher: ShelfDragWatcher) {
        for (point, time) in Path.made({ $0.shake(width: 120, rate: 4) }).points { watcher.moved(to: point, at: time) }
    }

    @Test func aShakenFileIsToldOnceAndEnds() {
        defer { pasteboard.releaseGlobally() }
        let watcher = watcher(.shaken)
        watcher.pressed()
        put(.fileURL)
        watcher.moved(to: .zero, at: 0)
        #expect(told.drags.isEmpty, "Only dragged so far")
        shake(watcher)
        shake(watcher)
        guard case .shaken = told.drags.first, told.drags.count == 1 else { Issue.record("\(told.drags)"); return }
        watcher.released()
        watcher.released()
        #expect(told.drags.count == 2 && told.drags.last == .ended)
    }

    @Test func alwaysTellsAtOnce() {
        defer { pasteboard.releaseGlobally() }
        let watcher = watcher(.always)
        watcher.pressed()
        put(.URL)
        shake(watcher)
        watcher.released()
        #expect(told.drags == [.started, .ended])
    }

    /// Both leave the pasteboard alone, whatever an earlier drag left on it.
    @Test(arguments: [ShelfOpening.shaken, .always]) func movingWindowsAndSelectingTextNeverCount(opening: ShelfOpening) {
        defer { pasteboard.releaseGlobally() }
        let watcher = watcher(opening)
        // Dragged out of the shelf itself, which the watcher does not see.
        put(.fileURL)
        watcher.pressed()
        shake(watcher)
        watcher.released()
        #expect(told.drags.isEmpty)
    }

    @Test func draggedTextNeverCounts() {
        defer { pasteboard.releaseGlobally() }
        let watcher = watcher(.shaken)
        watcher.pressed()
        put(.string)
        shake(watcher)
        watcher.released()
        #expect(told.drags.isEmpty)
        #expect(ShelfDragWatcher.isWanted([PasteboardPromise.types[0]]) && !ShelfDragWatcher.isWanted([.string, .rtf]))
    }

    // MARK: The choice

    @Test(arguments: [("true", ShelfOpening.always), ("false", .shaken), ("\"never\"", .never), ("\"always\"", .always), ("\"later\"", .shaken)])
    func theOldSwitchBecomesAChoice(saved: String, expected: ShelfOpening) {
        let values = Preferences.decode(Data(#"{"shelfOptions":{"opensOnDrag":\#(saved),"clearsAfterDays":7}}"#.utf8))
        #expect(values.shelfOptions.opensOnDrag == expected && values.shelfOptions.clearsAfterDays == 7)
        #expect(Preferences.decode(Preferences.encode(values)) == values)
        #expect(PreferenceValues().shelfOptions.opensOnDrag == .shaken)
    }
}
