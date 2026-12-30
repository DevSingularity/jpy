/// What people can change about Mirror. Every value needs a default.
struct MirrorOptions: Codable, Equatable {
    enum Shape: String, Codable { case tile, whole, circle }
    enum Photos: String, Codable { case shelf, clipboard }

    /// What calls send, whatever the tile measures.
    static let callAspect = 16.0 / 9
    static let zoomRange = 1.0...3.0

    /// Like a real mirror. Off shows what others see on a call.
    var isFlipped = true
    var zoom = 1.0
    /// Filling a whole page cuts off the top of the head.
    var shape = Shape.whole
    /// nil picks the built-in camera first.
    var camera: String?
    var hasLight = false
    var photos = Photos.shelf

    static func clamped(_ zoom: Double) -> Double { min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound) }

    /// 1, 1.5, 2 and 3, then back to 1.
    static func nextZoom(after zoom: Double) -> Double { [1.5, 2, 3].first { $0 > zoom + 0.01 } ?? 1 }
}
