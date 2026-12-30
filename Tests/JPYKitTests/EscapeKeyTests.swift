import Carbon.HIToolbox
import Testing
@testable import JPYKit

/// F20 is on no keyboard of today, so nobody who types here loses a key.
@MainActor @Suite(.serialized) struct EscapeKeyTests {
    /// What macOS sends when the key goes down. True when somebody used it.
    private func press() throws -> Bool {
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        let press = try #require(event)
        defer { ReleaseEvent(press) }
        var id = EventHotKeyID(signature: 0x6A70_6573, id: 9101)
        SetEventParameter(press, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        return SendEventToEventTarget(press, GetApplicationEventTarget()) == noErr
    }

    @Test func answersOnlyWhileItIsTaken() throws {
        let key = EscapeKey(code: kVK_F20)
        var count = 0
        key.press = { count += 1 }
        for round in 1...3 {
            key.take(true)
            #expect(try key.isTaken && press() && count == round)
            key.take(false)
            #expect(try !key.isTaken && !press() && count == round)
        }
    }

    @Test func nothingIsCalledOnceItIsGone() throws {
        var count = 0
        var key: EscapeKey? = EscapeKey(code: kVK_F20)
        key?.press = { count += 1 }
        key?.take(true)
        weak var gone = key
        key = nil
        #expect(gone == nil)
        #expect(try !press() && count == 0)
    }
}
