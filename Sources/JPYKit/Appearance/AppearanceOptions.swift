import Foundation

/// How jpy looks. Every value needs a default. The defaults are the first look.
struct AppearanceOptions: Codable, Hashable {
    enum Colours: String, Codable, CaseIterable { case own, one, none }
    enum Letters: String, Codable, CaseIterable { case rounded, standard }
    enum Surface: String, Codable, CaseIterable { case black, graphite }
    enum Outline: String, Codable, CaseIterable { case notch, floating }

    var colours = Colours.own
    /// Used by everything while `colours` is `one`.
    var accent = Pigment.mac
    /// By the raw value of a component. As text these are saved as an object, which reads back the same in any order.
    var ownColours: [String: Pigment] = [:]
    var letters = Letters.rounded
    var isWhiteWhileClosed = false
    // Only on displays without a camera. Next to one, anything but black would show where the hardware ends.
    var surface = Surface.black
    var outline = Outline.notch
}

/// A finished look to start from.
enum Look: String, CaseIterable, Identifiable {
    case original, mono, accent

    var id: Self { self }

    var title: String {
        switch self {
        case .original: "Original"
        case .mono: "Mono"
        case .accent: "Accent"
        }
    }

    var options: AppearanceOptions {
        switch self {
        case .original: AppearanceOptions()
        case .mono: AppearanceOptions(colours: .none, letters: .standard, isWhiteWhileClosed: true)
        case .accent: AppearanceOptions(colours: .one, surface: .graphite, outline: .floating)
        }
    }
}

extension AppearanceOptions {
    /// Components that have a colour other than the one they came with.
    var componentColours: [ActivityID: Pigment] {
        get { Dictionary(uniqueKeysWithValues: ownColours.compactMap { key, pigment in ActivityID(rawValue: key).map { ($0, pigment) } }) }
        set { ownColours = Dictionary(uniqueKeysWithValues: newValue.map { ($0.rawValue, $1) }) }
    }

    var palette: Palette {
        switch colours {
        case .own: Palette(changes: componentColours)
        case .one: Palette(source: .one(accent))
        case .none: Palette(source: .none)
        }
    }

    var closedPalette: Palette { isWhiteWhileClosed ? Palette(source: .none) : palette }
}
