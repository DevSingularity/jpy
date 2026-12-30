import AppKit
import SwiftUI
@testable import JPYKit

/// One thing VoiceOver can stop on.
struct AXItem {
    var role: String
    var label: String
    var value: String
    var hint: String
    var frame: CGRect
    var actions: [String]
    var isEnabled: Bool
    var isSelected: Bool
    var depth: Int

    static let controls: Set<String> = [
        "AXButton", "AXCheckBox", "AXPopUpButton", "AXMenuButton", "AXRadioButton", "AXSlider", "AXIncrementor", "AXTextField", "AXTextArea", "AXLink", "AXDisclosureTriangle", "AXImage",
    ]

    /// A symbol's file name, such as "curlybraces.square", is what SwiftUI falls back to. It is not a name.
    var lacksName: Bool {
        guard Self.controls.contains(role) else { return false }
        let isSymbolName = !label.contains(" ") && label == label.lowercased() && NSImage(systemSymbolName: label, accessibilityDescription: nil) != nil
        return label.isEmpty || isSymbolName
    }
}

/// Reads what SwiftUI tells VoiceOver, through the public NSAccessibility calls.
@MainActor
enum AccessibilityTree {
    static func read(_ view: some View, size: CGSize) -> [AXItem] {
        // SwiftUI builds the tree only for an assistive app. VoiceOver says it is there in this way.
        _ = NSApplication.shared
        NSApp.accessibilitySetValue(true, forAttribute: .init(rawValue: "AXEnhancedUserInterface"))
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // One turn is enough. A longer wait reads the same tree.
        RunLoop.main.run(until: .now)
        defer { window.contentView = nil }
        return children(of: host).flatMap { walk($0, depth: 0) }
    }

    private static func name(of title: AnyObject) -> String {
        let read = #selector(NSAccessibilityProtocol.accessibilityValue as (NSAccessibilityProtocol) -> () -> Any?)
        let label = (title.accessibilityLabel?() ?? nil) ?? ""
        guard label.isEmpty, let object = title as? NSObject, object.responds(to: read) else { return label }
        return object.perform(read)?.takeUnretainedValue() as? String ?? ""
    }

    private static let actionSelectors: [(String, Selector)] = [
        ("press", #selector(NSAccessibilityProtocol.accessibilityPerformPress)), ("increment", #selector(NSAccessibilityProtocol.accessibilityPerformIncrement)),
        ("decrement", #selector(NSAccessibilityProtocol.accessibilityPerformDecrement)), ("menu", #selector(NSAccessibilityProtocol.accessibilityPerformShowMenu)),
    ]

    private static func children(of element: AnyObject) -> [AnyObject] {
        ((element.accessibilityChildren?() ?? nil) ?? []).map { $0 as AnyObject }
    }

    private static func walk(_ element: AnyObject, depth: Int) -> [AXItem] {
        guard depth < 40, let object = element as? NSObject else { return [] }
        let role = (element.accessibilityRole?() ?? nil)?.rawValue ?? ""
        let label = (element.accessibilityLabel?() ?? nil) ?? ""
        let title = (element.accessibilityTitle?() ?? nil) ?? ""
        let read = #selector(NSAccessibilityProtocol.accessibilityValue as (NSAccessibilityProtocol) -> () -> Any?)
        let value = object.responds(to: read) ? object.perform(read)?.takeUnretainedValue() : nil
        // Form rows name a control through the text beside it.
        let linked = (element.accessibilityTitleUIElement?() ?? nil).map { name(of: $0 as AnyObject) } ?? ""
        var actions: [String] = []
        for (name, selector) in actionSelectors where element.isAccessibilitySelectorAllowed?(selector) == true { actions.append(name) }
        actions += ((element.accessibilityCustomActions?() ?? nil) ?? []).map(\.name)
        let item = AXItem(role: role, label: [label, title, linked].first { !$0.isEmpty } ?? "",
                          value: value.map { ($0 as? NSAttributedString)?.string ?? "\($0)" } ?? "",
                          hint: ((element.accessibilityHelp?() ?? nil) ?? ""),
                          frame: element.accessibilityFrame?() ?? .zero, actions: actions,
                          isEnabled: element.isAccessibilityEnabled?() ?? true, isSelected: element.isAccessibilitySelected?() ?? false, depth: depth)
        // AppKit's own arrows and tracks. VoiceOver stays on the control that holds them.
        if role == "AXScrollBar" || role == "AXIncrementor" { return [item] }
        return [item] + children(of: element).flatMap { walk($0, depth: depth + 1) }
    }
}
