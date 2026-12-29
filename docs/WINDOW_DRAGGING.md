# Window dragging

Parked. This branch holds the feature with most of its safety work. It is not ready to ship.

## What it does

Hold a key combination (Control Option by default) and drag anywhere in a window to move it. Right-drag resizes it from the nearest corner. A double-click fills the display, and another one restores the window. It is off by default and needs Accessibility.

## How it works

- `EventTap` listens to mouse buttons for the whole session on its own thread. The calls that reach the Mac sit behind `EventTap.Mac`.
- `DragDecider` is a value type that decides who gets each event. A press is taken at once, before anyone knows whether a window is under it, and stays held until the pointer moves.
- `WindowDrag` connects the two, looks up and moves windows on a serial queue, and checks once a second whether the tap may stay.
- `WindowsModel` starts it only while the component is in use, the option is on and access is granted.

One rule comes first: when in doubt, let the click through and drop the tap. A lost drag is fine, a lost click is not.

## Fixed from the safety review

These are written and build. Only a few of them have tests, see "Tests" below.

- **Tap turned back on without a limit.** After an interruption the tap stays off for a second, and comes back only if a real question to another app proves access. The fourth interruption in 30 seconds turns the option off and says so in settings.
- **Replayed events known by one field.** They now carry a mark and the process ID. A handed-back event that returns without either is recognised by type, button and place, once. More than 30 handed-back presses in 10 seconds turn the option off.
- **Late clicks.** A press without an answer after 0.25 seconds goes back to the app, and a window found later stays where it is. A failed click older than 0.5 seconds is dropped.
- **Clicks without movement vanished.** They now go back to the app on release. A double-click is still used to fill.
- **Stopping order.** State is cleared before the tap is turned off.
- **Threads left behind.** Stopping also ends the run loop of the tap's thread.
- **Two quick drags losing their positions.** Each drag keeps its own newest position.
- **Shown as on while the tap was off.** Lost access stops everything before asking again.
- **Handed-back drags losing detail.** Copies of the original events are posted, and up to 32 are kept while waiting.
- **Accessibility timeout changed for the whole app.** It is set once, and other elements set their own.
- **Click count of 0 treated as a double-click.**
- **A way out without the mouse.** Holding Escape for about two seconds turns the option off.

## Open

- The snap area for a double-click is still fetched from the main thread. A busy main thread now means the click goes back and nothing fills.
- A failed fill that was already under way loses its click when it is older than 0.5 seconds.
- A single modifier such as Command still makes a double-click fill the window, which gets in the way of ordinary double-clicks with that key. Offering only two-key combinations would solve it.
- An interruption can hand back a click that macOS already delivered itself, so it might arrive twice.
- Double-click fills the display that holds most of the window, which may not be the one under the pointer.

## Tests

Four older tests fail, because they describe the earlier behaviour: `handsEverythingBackInOrder`, `everySecondClickFills`, `goesOnAfterMacOSTurnsItOff` and `theTapLetsGoWhenAccessChanges`. The first two reuse one point, which now counts as a returning event. The other two expect the tap to come back or stop without the check that runs once a second.

Still to write:

- `EventTap`: marks, copies, staying off after a disable, and its thread ending. Use `EventTap.Mac`, never a real tap.
- `WindowDrag`: repeated interruptions, an outdated access answer, Escape, a press without an answer, looping events, two drags at once, and a stop during a press.
- The message in settings after it turned itself off.

## Check on a real Mac before it ships

1. Click the desktop with the keys held. Exactly one click must arrive.
2. Turn off Accessibility for jpy during a drag, then remove it from the list, clicking all the time.
3. Pause an app, then drag and double-click its window.
4. Hold Escape for two seconds while the option is on. It must turn off, without a permission prompt for reading the key.
5. Command-click links and files with Command as the modifier. Every click must arrive.
6. Click, drag and right-click a full screen app with the keys held.
7. Quit jpy during a drag, and put the Mac to sleep during another. The mouse must work normally afterwards.
8. Check that another app's mouse tool running at the same time does not cause repeated clicks.
