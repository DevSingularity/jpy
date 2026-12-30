import AppKit
import SwiftUI
@testable import JPYKit

/// Presses keys in a window that never reaches the screen, and says where the focus went.
@MainActor
final class KeyboardWalk {
    struct Stop: Equatable {
        var role: String
        var label: String
        /// From the top left of the view.
        var frame: CGRect
    }

    enum Key: UInt16 {
        case tab = 48, space = 49, delete = 51, escape = 53, left = 123, right = 124, down = 125, up = 126

        var characters: String {
            switch self {
            case .tab: "\t"
            case .space: " "
            case .delete: "\u{7F}"
            case .escape: "\u{1B}"
            case .left: "\u{F702}"
            case .right: "\u{F703}"
            case .down: "\u{F701}"
            case .up: "\u{F700}"
            }
        }
    }

    private final class KeyWindow: NSPanel {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    /// AppKit offers passwords for a focused field in a view from another process. That view expects a running app and aborts the test run.
    private static let refusesOtherProcesses: Void = {
        let request = NSSelectorFromString("requestViewController:connectionHandler:")
        guard let type = NSClassFromString("NSRemoteViewController"), let method = class_getClassMethod(type, request) else { return }
        let refuse: @convention(block) (AnyObject, AnyObject?, AnyObject?) -> AnyObject? = { _, _, _ in nil }
        method_setImplementation(method, imp_implementationWithBlock(refuse))
    }()

    private let window: NSWindow
    private let host: NSView

    init(_ view: some View, size: CGSize) {
        AccessibilityTree.wake()
        _ = Self.refusesOtherProcesses
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        self.host = host
        window = KeyWindow(contentRect: CGRect(origin: CGPoint(x: -4000, y: -4000), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // SwiftUI moves the focus only in a key window.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        settle()
        if window.firstResponder === window { window.makeFirstResponder(host) }
        settle()
    }

    var items: [AXItem] { AccessibilityTree.items(in: host) }

    func close() { window.contentView = nil }

    var focus: Stop? { find(in: host, depth: 0) }

    func press(_ key: Key, _ modifiers: NSEvent.ModifierFlags = []) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window.windowNumber, context: nil, characters: key.characters,
                                           charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.rawValue) else { return }
        window.sendEvent(event)
        settle()
    }

    /// Every place Tab stops at, until it comes round again.
    func stops(limit: Int = 90) -> [Stop] {
        var found: [Stop] = focus.map { [$0] } ?? []
        for _ in 0..<limit {
            press(.tab, isInLongText ? .control : [])
            guard let next = focus else { continue }
            if found.contains(next) { break }
            found.append(next)
        }
        return found
    }

    /// There Tab types a tab, and Control Tab leaves, as everywhere in macOS.
    private var isInLongText: Bool { (window.firstResponder as? NSTextView)?.isFieldEditor == false }

    private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }

    private func find(in element: AnyObject, depth: Int) -> Stop? {
        guard depth < 40 else { return nil }
        for child in (element.accessibilityChildren?() ?? nil) ?? [] {
            if let found = find(in: child as AnyObject, depth: depth + 1) { return found }
        }
        guard element.isAccessibilityFocused?() == true, let frame = element.accessibilityFrame?(), element !== host else { return nil }
        let origin = window.frame
        return Stop(role: (element.accessibilityRole?() ?? nil)?.rawValue ?? "", label: AccessibilityTree.label(of: element),
                    frame: CGRect(x: frame.minX - origin.minX, y: origin.maxY - frame.maxY, width: frame.width, height: frame.height))
    }
}
