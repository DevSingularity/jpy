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

extension HotKeyCenter.Action {
    /// As written on the shortcuts page, and in the middle of a sentence about a clash.
    var title: String {
        switch self {
        case .quick: "Search"
        case .clipboard: "Clipboard history"
        case .pasteNext: "Paste one after another"
        case .act(let action): action.title
        case .window(let action): action.title
        case .capture(let action): action.title
        case .component(let activity): "\(activity.title) window"
        case .result: "A result of Search"
        }
    }
}

extension PreferenceValues {
    /// Every global shortcut in one place, wherever it is stored.
    subscript(shortcut action: HotKeyCenter.Action) -> HotKey? {
        get {
            switch action {
            case .quick: quickShortcut
            case .clipboard: clipboardShortcut
            case .pasteNext: clipboardOptions.pasteNextShortcut
            case .act(let action): actionShortcuts[action]
            case .window(let action): windowsOptions.shortcuts[action]
            case .capture(let action): captureOptions.shortcuts[action]
            case .component(let activity): standaloneOptions.shortcuts[activity]
            case .result(let id): searchHandles[id]?.shortcut
            }
        }
        set {
            switch action {
            case .quick: quickShortcut = newValue
            case .clipboard: clipboardShortcut = newValue
            case .pasteNext: clipboardOptions.pasteNextShortcut = newValue
            case .act(let action): actionShortcuts[action] = newValue
            case .window(let action): windowsOptions.shortcuts[action] = newValue
            case .capture(let action): captureOptions.shortcuts[action] = newValue
            case .component(let activity): standaloneOptions.shortcuts[activity] = newValue
            case .result(let id): searchHandles.change(id, name: action.title) { $0.shortcut = newValue }
            }
        }
    }

    /// Windows, Capture and Clipboard only answer while they are in use. Everything else always does.
    func activeShortcut(_ action: HotKeyCenter.Action) -> HotKey? {
        switch action {
        case .pasteNext where !running.contains(.clipboard), .window where !inUse.contains(.windows), .capture where !inUse.contains(.capture): nil
        default: self[shortcut: action]
        }
    }

    /// Recorded shortcuts other than this one, to catch two that are the same.
    func namedShortcuts(except owner: HotKeyCenter.Action) -> [(name: String, key: HotKey)] {
        shortcutActions.filter { $0 != owner }.compactMap { action in self[shortcut: action].map { (title(of: action), $0) } }
    }

    /// Everything a shortcut can be recorded for, with the results of Search that have one.
    var shortcutActions: [HotKeyCenter.Action] { HotKeyCenter.Action.allCases + searchHandles.filter { $0.shortcut != nil }.map { .result($0.id) } }

    /// With the name of a result, which only the preferences know.
    func title(of action: HotKeyCenter.Action) -> String {
        if case .result(let id) = action, let handle = searchHandles[id] { handle.name } else { action.title }
    }
}

enum ShortcutRules {
    /// On Command alone, what types, Return, Tab, Delete and the arrows belong to the app in front, Search too.
    private static func isCommon(_ code: Int) -> Bool { (0...kVK_Delete).contains(code) && code != kVK_Space || (kVK_LeftArrow...kVK_UpArrow).contains(code) }

    static func problem(_ key: HotKey, others: [(name: String, key: HotKey)], system: [HotKey], isTaken: (HotKey) -> Bool) -> ShortcutProblem? {
        // Shift alone still types a character.
        guard !key.modifiers.isDisjoint(with: [.command, .option, .control]) else { return .bareKey }
        if key.modifiers == .command, isCommon(Int(key.keyCode)) { return .commonCommand }
        if let other = others.first(where: { $0.key == key }) { return .usedByJPY(other.name) }
        if system.contains(key) { return .usedByMacOS }
        return isTaken(key) ? .usedByAnotherApp : nil
    }

    /// Up to three with the same key that work right now. Option and Shift type a character on many keyboards, so that pair comes late.
    static func free(insteadOf key: HotKey, others: [(name: String, key: HotKey)], system: [HotKey], isTaken: (HotKey) -> Bool) -> [HotKey] {
        let choices: [NSEvent.ModifierFlags] = [[.control, .option], [.control, .shift], [.control, .option, .command], [.option, .shift], [.control, .option, .shift]]
        return Array(choices.map { HotKey(keyCode: key.keyCode, modifiers: $0) }
            .filter { $0 != key && problem($0, others: others, system: system, isTaken: isTaken) == nil }.prefix(3))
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
