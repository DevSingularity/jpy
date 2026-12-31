import SwiftUI

struct KeyboardLockTile: View {
    let keyboard: KeyboardLock

    var body: some View {
        ToolTile(symbol: "keyboard.fill", title: "Lock the keyboard") {
            Text("To clean it").font(.islandTitle).lineLimit(1)
        } controls: {
            Text("The mouse still works, and it ends by itself").font(.islandCaption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.bottom, 8)
            LengthChips(keyboard: keyboard)
        }
    }
}

struct KeyboardLockRow: View {
    let keyboard: KeyboardLock

    var body: some View {
        ToolRow(symbol: "keyboard.fill", title: "Lock keyboard", detail: "To clean it") { LengthChips(keyboard: keyboard) }
    }
}

private struct LengthChips: View {
    let keyboard: KeyboardLock

    var body: some View {
        HStack(spacing: 3) {
            ForEach(KeyboardLock.Length.allCases) { length in
                Button { keyboard.lock(for: length) } label: { Text(length.title).font(.islandBody).fixedSize().padding(.horizontal, 8).frame(height: 28) }
                    .buttonStyle(ChipStyle(radius: 14))
                    .help("Lock the keyboard for \(length.spoken)")
                    .accessibilityLabel("Lock the keyboard for \(length.spoken)")
            }
        }
    }
}

/// Takes the place of all tools while the keyboard is locked, or when it could not be.
struct KeyboardLockNotice: View {
    let keyboard: KeyboardLock
    @Environment(\.openURL) private var openURL

    var body: some View {
        switch keyboard.trouble {
        case nil:
            VStack(spacing: 6) {
                Text(keyboard.timeLeft ?? "").font(.islandHero)
                Text("Keyboard locked").font(.islandTitle).foregroundStyle(Theme.secondary)
                Button("Unlock", action: keyboard.unlock).buttonStyle(IslandButtonStyle(kind: .filled)).padding(.top, 2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .needsAccess where AccessMemory.shared.isForgotten: access(AccessMemory.explanation)
        case .needsAccess where keyboard.hasAsked: access(AppAccess.system.howTo)
        case .needsAccess:
            Notice(symbol: "keyboard.fill", title: "Lock the keyboard to clean it", message: "macOS asks for \(AppAccess.system.name) before an app can hold back keys.",
                   actionTitle: "Allow access", action: keyboard.askForAccess, other: ("Not now", keyboard.dismissTrouble))
        case .passwordField:
            Notice(symbol: "key.fill", title: "A password field has the keyboard", message: "macOS hides its keys from jpy. Leave the field, then try again.",
                   actionTitle: "OK", action: keyboard.dismissTrouble)
        case .refused:
            Notice(symbol: "exclamationmark.triangle.fill", title: "Could not lock the keyboard", message: "macOS did not allow it.",
                   actionTitle: "Try again", action: { keyboard.lock() }, other: ("Not now", keyboard.dismissTrouble))
        }
    }

    private func access(_ message: String) -> some View {
        Notice(symbol: "lock.fill", title: AppAccess.system.offTitle, message: message,
               actionTitle: "Open System Settings", action: { openURL(AccessMemory.settingsPage) }, other: ("Not now", keyboard.dismissTrouble))
    }
}
