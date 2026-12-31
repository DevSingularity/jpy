import AppKit
import IOKit.hidsystem
import Testing
@testable import JPYKit

/// Stands in for the keyboard. Nothing here ever holds back a real key.
@MainActor private final class FakeKeys: KeyBlocking {
    var isAllowed = true, isPasswordFieldActive = false, refuses = false
    private(set) var asked = 0, blocks = 0
    private(set) var end: ContinuousClock.Instant?
    private(set) var onEnd: (@MainActor () -> Void)?
    var isBlocking: Bool { end != nil }

    func askForAccess() { asked += 1 }
    func block(until end: ContinuousClock.Instant, onEnd: @escaping @MainActor () -> Void) -> Bool {
        guard !refuses else { return false }
        (self.end, self.onEnd) = (end, onEnd)
        blocks += 1
        return true
    }
    func release() { (end, onEnd) = (nil, nil) }
}

@MainActor @Suite struct KeyboardLockTests {
    private let keys = FakeKeys(), center = NotificationCenter()
    private let sleep = Notification.Name("sleep"), quit = Notification.Name("quit")

    private func make() -> KeyboardLock { KeyboardLock(keys: keys, endings: [(center, sleep), (center, quit)]) }

    @Test func theTimerAlwaysEndsIt() async throws {
        let lock = make()
        var ends = 0
        lock.ended = { ends += 1 }
        lock.lock(for: .milliseconds(300))
        #expect(lock.isLocked && keys.isBlocking && lock.timeLeft == "0:01")
        try await eventually("ends") { !lock.isLocked }
        #expect(!keys.isBlocking && ends == 1)
    }

    @Test func countsDownInSeconds() async throws {
        let lock = make()
        lock.lock(for: .milliseconds(90_200))
        #expect(lock.secondsLeft == 91)
        // Any later second will do, because a busy Mac can miss one.
        try await eventually("counts") { (lock.secondsLeft ?? 91) < 91 }
        #expect(lock.isLocked)
        lock.unlock()
    }

    /// Longer than wiping takes would only be longer to wait.
    @Test func neverLongerThanTwoMinutes() throws {
        #expect(KeyboardLock.Length.allCases.map(\.rawValue).max() == 120)
        let lock = make()
        for length in KeyboardLock.Length.allCases {
            lock.lock(for: length)
            let end = try #require(keys.end)
            #expect(end <= .now + .seconds(length.rawValue), "The keys know the end themselves")
            lock.unlock()
        }
    }

    @Test func aClickSleepOrQuittingEndsIt() {
        let lock = make()
        for end in [{ lock.unlock() }, { center.post(name: sleep, object: nil) }, { center.post(name: quit, object: nil) }, { keys.onEnd?() }] {
            lock.lock()
            #expect(keys.isBlocking && lock.timeLeft == "1:00")
            end()
            #expect(!keys.isBlocking && !lock.isLocked)
        }
        #expect(keys.blocks == 4)
    }

    @Test func theRealEndingsAreSleepLockAndQuit() {
        #expect(Set(KeyboardLock.endings.map(\.name)) == [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                                                          Notification.Name("com.apple.screenIsLocked"), NSApplication.willTerminateNotification])
    }

    @Test func aSecondPressDoesNotMakeItLonger() {
        let lock = make()
        lock.lock(for: .half)
        let end = keys.end
        lock.lock(for: .twoMinutes)
        #expect(keys.end == end && keys.blocks == 1)
        lock.unlock()
    }

    @Test func withoutPermissionItExplainsItselfAndAsksOnlyAfterAClick() {
        let lock = make()
        keys.isAllowed = false
        lock.lock()
        #expect(!lock.isLocked && lock.trouble == .needsAccess && keys.asked == 0 && !lock.hasAsked)
        lock.askForAccess()
        #expect(keys.asked == 1 && lock.hasAsked)
        lock.look()
        #expect(lock.trouble == .needsAccess)
        keys.isAllowed = true
        lock.look()
        #expect(lock.trouble == nil && !lock.isLocked, "Allowed, but nobody pressed Lock again")
    }

    @Test func itDoesNotPretendWhenTheKeysCannotBeHeld() {
        let lock = make()
        keys.isPasswordFieldActive = true
        lock.lock()
        #expect(lock.trouble == .passwordField && keys.blocks == 0)
        (keys.isPasswordFieldActive, keys.refuses) = (false, true)
        lock.lock()
        #expect(lock.trouble == .refused && !lock.isLocked)
        keys.refuses = false
        lock.lock()
        #expect(lock.trouble == nil && lock.isLocked)
        lock.unlock()
    }

    // MARK: Keys

    @Test func onlyKeysAreHeldNeverTheMouse() {
        #expect(Set(KeyGate.types.map(\.rawValue)) == [10, 11, 12, 14])
        let mouse: [CGEventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .mouseMoved, .leftMouseDragged, .scrollWheel, .otherMouseDown]
        #expect(mouse.allSatisfy { KeyGate.mask & (1 << $0.rawValue) == 0 })
        var gate = KeyGate(modifiers: [])
        #expect(gate.special(subtype: 7, data: 0) == .pass, "The buttons of a mouse")
        #expect(gate.special(subtype: 8, data: Int(NX_POWER_KEY) << 16 | 0x0a00) == .pass)
        #expect(gate.special(subtype: 8, data: 0x0a00) == .hold && gate.special(subtype: 8, data: 0x0b00) == .hold, "Volume up")
        #expect(gate.special(subtype: 8, data: 1 << 16 | 0x0b00) == .pass, "Went down before the lock")
    }

    @Test func whatWasDownBeforeCanBeLetGo() {
        var gate = KeyGate(modifiers: [.maskCommand, .maskShift, .maskAlphaShift])
        #expect(gate.key(36, isDown: true, isRepeat: true) == .hold)
        #expect(gate.key(36, isDown: false) == .pass, "Return started the lock and is still down")
        #expect(gate.key(0, isDown: true) == .hold && gate.key(0, isDown: false) == .hold)
        #expect(gate.modifiers([.maskCommand, .maskShift, .maskControl]) == .hold, "A new one is held back")
        #expect(gate.modifiers([.maskShift, .maskControl]) == .passWith([.maskShift]), "Command is let go, Control is still not heard")
        #expect(gate.modifiers([.maskControl]) == .passWith([]))
        #expect(gate.modifiers([]) == .hold)
    }

    // MARK: In the notch

    private func services() -> Services {
        let preferences = Preferences(defaults: nil)
        (preferences.values.pages, preferences.values.pinned, preferences.values.compactOrder) = ([Page(left: .notes, right: nil)], [], [])
        return Services(preferences: preferences, tools: ToolsModel(awake: KeepAwake(defaults: nil), colors: ColorPicker(defaults: nil, sample: { _ in }, write: { _ in }),
                                                                    microphone: Microphone(defaults: nil), keyboard: make(), preferences: preferences))
    }

    @Test func theButtonIsBesideTheCameraWhateverPeopleChose() async throws {
        let services = services()
        services.preferences.values.showsAlertsInFullscreen = false
        #expect(services.whileClosed().items.isEmpty && services.fullscreenAlert == nil)
        services.hud.show(HUDEvent(kind: .volume, symbol: "speaker", tint: .white, text: "50"))
        await services.run(.lockKeyboard) { _ in Issue.record("Nothing to explain") }
        let closed = services.whileClosed()
        #expect(closed.hud == nil && closed.items.first?.leading == "Keyboard locked" && closed.items.first?.text == "1:00" && closed.offer?.title == "Unlock")
        #expect(services.layout().hasJoin && services.fullscreenAlert?.offer != nil)
        closed.offer?.action()
        #expect(!keys.isBlocking && services.whileClosed().offer == nil)
    }

    @Test func aFilmOrARecordingDoesNotHideTheWayOut() async {
        let services = services()
        let alerts = FullscreenAlerts(services: services, filled: { [1] }) {}
        alerts.isBusy = { _ in true }
        await services.run(.lockKeyboard) { _ in }
        alerts.look()
        #expect(alerts.shown == [1])
        services.tools.keyboard.unlock()
        alerts.look()
        #expect(alerts.shown.isEmpty)
    }

    @Test func aCommandThatCannotLockShowsWhy() async {
        let services = services()
        var revealed: [ActivityID] = []
        keys.isAllowed = false
        await services.run(.lockKeyboard) { revealed.append($0) }
        #expect(revealed == [.tools] && !services.tools.keyboard.isLocked)
        #expect(services.tools.escape() && services.tools.keyboard.trouble == nil && !services.tools.escape())
    }

    @Test func removingToolsLetsGoOfTheKeys() async {
        let services = services()
        await services.run(.lockKeyboard) { _ in }
        services.tools.stop()
        #expect(!keys.isBlocking)
    }

    @Test func demoHoldsNothing() {
        let lock = make()
        lock.loadDemo()
        lock.lock()
        #expect(!lock.isLocked && keys.blocks == 0)
    }
}
