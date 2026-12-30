import AppKit
import Carbon.HIToolbox

enum ShortcutProblem: Equatable {
    case bareKey, commonCommand, usedByJPY(String), usedByMacOS, usedByAnotherApp

    var message: String {
        switch self {
        case .bareKey: "Add Command, Option or Control to the key."
        case .commonCommand: "Every app uses that one. Add another modifier."
        case .usedByJPY(let name): "Already used for \(name)."
        case .usedByMacOS: "macOS uses that one. Pick another, or turn it off in Keyboard settings."
        case .usedByAnotherApp: "Another app holds that shortcut. Pick another, or change it there."
        }
    }
}

/// Everything in jpy a global shortcut can start.
enum ShortcutOwner: Equatable {
    case quick, clipboard, pasteNext, window(WindowAction), component(ActivityID)
}

extension PreferenceValues {
    /// Recorded shortcuts other than `owner`'s, to catch two that are the same.
    func namedShortcuts(except owner: ShortcutOwner) -> [(name: String, key: HotKey)] {
        let main: [(ShortcutOwner, String, HotKey?)] = [(.quick, "Search", quickShortcut), (.clipboard, "Clipboard history", clipboardShortcut),
                                                        (.pasteNext, "Paste one after another", clipboardOptions.pasteNextShortcut)]
        let windows = WindowAction.allCases.map { (ShortcutOwner.window($0), $0.title, windowsOptions.shortcuts[$0]) }
        let components = ActivityID.allCases.map { (ShortcutOwner.component($0), "the \($0.title) window", standaloneOptions.shortcuts[$0]) }
        return (main + windows + components).filter { $0.0 != owner }.compactMap { entry in entry.2.map { (entry.1, $0) } }
    }
}

enum ShortcutRules {
    /// Edit, window and app commands on Command alone.
    private static let common: Set<Int> = [
        kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_F, kVK_ANSI_H, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q,
        kVK_ANSI_R, kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Z, kVK_ANSI_Comma, kVK_Return, kVK_Delete,
    ]

    static func problem(_ key: HotKey, others: [(name: String, key: HotKey)], system: [HotKey], isTaken: (HotKey) -> Bool) -> ShortcutProblem? {
        // Shift alone still types a character.
        guard !key.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .bareKey }
        if key.modifiers == .command, common.contains(Int(key.keyCode)) { return .commonCommand }
        if let other = others.first(where: { $0.key == key }) { return .usedByJPY(other.name) }
        if system.contains(key) { return .usedByMacOS }
        return isTaken(key) ? .usedByAnotherApp : nil
    }

    /// Shortcuts macOS has switched on, such as Spotlight.
    static func systemShortcuts() -> [HotKey] {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
                  let code = entry[kHISymbolicHotKeyCode as String] as? Int, (0..<0xFFFF).contains(code),
                  let flags = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
            return HotKey(keyCode: UInt16(code), modifiers: modifiers(carbon: flags))
        }
    }

    static func modifiers(carbon flags: Int) -> NSEvent.ModifierFlags {
        var modifiers: NSEvent.ModifierFlags = []
        if flags & cmdKey != 0 { modifiers.insert(.command) }
        if flags & optionKey != 0 { modifiers.insert(.option) }
        if flags & controlKey != 0 { modifiers.insert(.control) }
        if flags & shiftKey != 0 { modifiers.insert(.shift) }
        return modifiers
    }

    /// Registers for an instant. macOS only refuses when the other app asked for the shortcut exclusively.
    @MainActor
    static func isTaken(_ key: HotKey) -> Bool {
        var flags = 0
        if key.modifiers.contains(.command) { flags |= cmdKey }
        if key.modifiers.contains(.option) { flags |= optionKey }
        if key.modifiers.contains(.control) { flags |= controlKey }
        if key.modifiers.contains(.shift) { flags |= shiftKey }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key.keyCode), UInt32(flags), EventHotKeyID(signature: 0x6A707970, id: 1),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if let reference { UnregisterEventHotKey(reference) }
        return status == eventHotKeyExistsErr
    }
}

extension NSEvent.ModifierFlags {
    /// In the order macOS menus use.
    var symbols: String {
        [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")].filter { contains($0.0) }.map(\.1).joined()
    }
}

extension HotKey {
    var label: String { modifiers.symbols + keyName }

    private var keyName: String {
        let named: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
        ]
        return named[Int(keyCode)] ?? typed ?? "Key \(keyCode)"
    }

    /// What the key types on the current keyboard layout.
    private var typed: String? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { bytes in
            UCKeyTranslate(bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return nil }
        let text = String(utf16CodeUnits: characters, count: length).uppercased()
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }
}
