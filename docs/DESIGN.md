# jpy design language

The notch is hardware. jpy should look like the hardware got bigger, not like a window opened under it.

## Principles

1. **Ink first.** The panel itself is pure black, with no border, gradient, glow or shadow. Light lives only on the tiles inside it. It has to vanish into the camera housing. Only a display without a camera may have graphite or a floating shape.
2. **One signal per activity.** Each activity owns one flat colour from `Theme`, which people can change. Use it for live state and data, never as decoration. Everything else is white at three strengths.
3. **Concentric corners.** Panel radius 34, margin 14, tile radius 20. Anything nested deeper keeps subtracting.
4. **One big fact.** Each half tile has a single hero value readable in under a second. Support it with at most two quieter groups.
5. **Closed is still useful.** The closed notch shows a number, not a logo. A second running activity becomes a detached bubble.
6. **Quick open, calm close.** Neither overshoots, and both can be interrupted. The page grows and shrinks with the shape, on the same spring, so it is never cut by it. Reduce Motion replaces both with a fade.

## Words

Fourteen words, always used the same way, in the app and in the docs.

| Word | Means | Not |
|---|---|---|
| **Notch** | Where jpy lives, open or closed, also when it is drawn on a Mac without one. Only where that has to be explained, say "a small black island at the top of the screen" | island, bar |
| **Component** | One thing you can add, such as Timer | widget, plugin, module |
| **Page** | What you swipe between: one component, or two halves | tab, screen |
| **While closed** | What shows beside the camera when jpy is not open. An option for it is called "What shows while closed" | compact, collapsed, beside the camera as the name of an option |
| **Header** | The row above the pages, with up to four components | header shortcut |
| **Shortcut** | Keys that work in every app. Those of the Shortcuts app are **Apple Shortcuts** | hotkey |
| **Settings** | jpy's own, always with a capital. The Mac's are **System Settings**, and a button that opens them says "Open System Settings" | preferences, privacy settings |
| **Setup** | A saved arrangement with a name | profile, layout |
| **Scene** | Where your open windows stand, saved with a name. You **bring it back**. A layout is one place to snap one window to | arrangement, workspace, window setup |
| **Copy** | One thing in the clipboard history | clip, entry |
| **Focus round** | One stretch of focus with its break. A session is only something Agents shows | focus session, pomodoro |
| **Remove** | Takes something out of a place, and the thing itself stays. **Delete** means it is gone. **Erase** is only for everything at once | clear, for one thing |
| **Loading** | With what is loading: "Loading copies", "Loading forecast" | reading, checking, looking for |
| **Try again** | The button after something failed. The text before it starts with "Could not" | retry, unavailable, failed to |

Pomodoro, widget and the like may still be words Search understands.

## Notch or window

The notch is for what stays in sight. A window is for what you need now. Every component works in both, from the same view.

- A component that is not in the notch runs only while its window is open. A timer that is running and a Mac that is kept awake carry on after the window closes, because closing the window does not mean stop.
- A window is one component on the notch's black, with a header to pin and close it. It takes the keyboard without bringing jpy to the front.
- Escape first leaves an open form. Then Escape, a click in another app, and another part of jpy taking the keyboard close it, unless it is pinned. Permission prompts, the menu bar and the Dock do not count as another app. Shelf, Teleprompter and Windows start pinned, because using them means clicking elsewhere.
- Nothing runs in a pinned window while the Mac is locked, the display is off or somebody else is signed in.
- Teleprompter opens at the top of the display, close to the camera. The rest open in the upper middle, and all of them stay where you put them.
- Search, shortcuts, links and the button in the notch all open the same window. A link can only show a component. Script has no link, because showing it runs a command.
- A shortcut that does something (join, mute, script, focus) says what it did beside the camera and leaves the keyboard where it is. It starts a component only for that job and lets go of it afterwards.
- The window fades in and closes at once. Reduce Motion leaves out the fade.

## Light and gradients

A gradient here is light on a surface, never decoration.

- One source, straight above. Tiles use `Theme.surface` and the half-point `Theme.rim`.
- One hue per gradient, changing in brightness. Neighbouring hues only where the data has them, such as a temperature range or the sky. Always `.colorSpace(.perceptual)`, so the middle never goes grey.
- Allowed on: tile surfaces, data fills (`Theme.lit`), and the weather sky.
- Not allowed on text, icons, buttons or the panel. No purple to blue, rainbow, blobs, or glow around things.
- Text on a gradient keeps 4.5:1 at its worst point.

## Premium means

- Every control answers within one frame: hover, press and keyboard focus all look different.
- Things seen a hundred times a day do not animate. Search and clipboard appear at once and results never fade in.
- When the closed notch goes from one thing to another, the old one fades out before the new one can be read.
- A tap in the trackpad only where a finger rests on it: opening by hover, by swipe or with a file. Never on a click, and never without something to see.
- Numbers roll, they do not blink. One that changes by itself every few seconds, as in System, swaps instead: rolling it takes more than twice the work of everything else on the tile. Layout never moves when a value changes width.
- Icons share one optical size and weight in a row. Baselines line up across a tile.
- Real content first: thumbnails, app icons, colour swatches. No placeholder art.
- Empty and failed states get the same care as full ones.

## What to check

Each of these can be seen in a picture from `scripts/render.sh`, or in one of `jpy --film <folder>`, which draws a movement every 40 milliseconds.

- **Corners share a centre.** The radius of what lies inside is that of what is around it, minus the gap: 34 for the panel, 20 for a tile, 14 for a row that lights up 6 points from its edge (`Theme.rowRadius`), 6 for a card on the margin. A capsule is half its height.
- **One margin.** Text, icons and cards of a tile end 14 points from its edge. A row or a button that lights up reaches past it, so its words do not. Digits are equally wide, so a hero that starts with 1 uses `opticalMargin`.
- **One height.** The title of every tile sits at the same height (`tileHeader`). Two columns start on one line and end on one line.
- **Nothing readable is faded.** A list that ends a tile fades in the margin under it (`FadingScroll(bleeds: true)`). A row that fits is never dimmed.
- **Snug around the camera.** What is shown there is as wide as its words, 8 points from the edge, and stands in the same places for items and alerts. Measure text, never guess from its number of letters.
- **Black stays black.** What comes out of the notch is solid from its first frame. Only what is on it fades.
- **Content travels with the shape.** No frame of a movement cuts through a word.
- **One thing at a time.** Two pages never lie on top of each other, and the panel is never empty between them. A page is there at once and comes 12 points from its own side, less than the margin, so it never touches the edge.
- **A spring keeps its speed.** Turn round halfway, and it goes on from where it is. No overshoot.
- **What is chosen looks chosen.** A place, such as a page, is its own colour on grey. A choice, such as a segment, is filled.
- **It fits the longest case.** 12-hour time, German dates, Fahrenheit, 100%, a name that does not fit.

## Type

SF Pro Rounded with tabular digits, through the `Font.island…` styles (the code still says island in places): display 56, hero 38, value 22, title 13, body 12, caption 11. Display is for the one number of a component that has a whole page to itself; it stands on the bottom of the tile. Nothing smaller than 11 except the battery ring and page tabs. Sentence case.

## Space

A half tile is 301 x 156 and a full one is 612 x 156. A half tile leaves out what is only worth saying when something is wrong, so it shows less instead of the same things smaller. Columns side by side in a tile are equally wide and equally high. On a whole page the strip of days is the date, so no number repeats it. Tile padding is 14, gaps are multiples of 2. Nothing scrolls sideways, because sideways swipes change pages.

## States

Every activity handles: ready, loading, empty, permission needed, and failed. The last four use `Notice`, say what happened, and offer the next step. Never show invented numbers for missing data.

## Keyboard

The same key does the same thing in every component. New ones use these before adding any of their own.

| Key | Does |
| --- | --- |
| Tab, Shift Tab | Next or previous button. One column, then the next, one tile, then the next. |
| Up, Down | Move in a list. In the script, one line. |
| Left, Right | Change a value: the tape, the hour, the day, the reading speed. In a grid, move sideways. |
| Space | Press the button. Where nothing can be pressed, its one main action: play the script, mark a free hour, preview a file. |
| Page Up, Page Down | In the script, read the part again, or start and go to the next part. A clicker sends the same keys. |
| Return | Finish what is typed, or open what is chosen. |
| Delete | Take out the chosen row or file, only where Undo is offered. |
| Escape | One step back: a form or a message, then the panel. |

- Opened with the keyboard, the panel starts in the first tile. Opened with the pointer, it never takes the keyboard from the app in front.
- A click takes the keyboard only for what needs keys: text, the tape, the hours in Clocks, the script. A click on a button, such as the arrows to another day, leaves the typing with the app in front.
- Escape closes a panel that was opened on purpose, by a click, a swipe, a shortcut or the menu, also while the app in front has the keyboard. After resting the pointer on the notch, Escape still belongs to that app, until you click or swipe in the panel.
- A swipe up closes the panel, except where a list or a script scrolls under the fingers.
- In long text Tab types a tab, and Control Tab leaves, as everywhere in macOS.
- A field with results under it keeps the keyboard, and the arrows choose a result.
- Buttons take Tab when Keyboard navigation is on in System Settings, as in other Mac apps. Text, the tape, the hour slider and the script always do.
- Controls that show on hover also show when they have the focus.
- Lists use `arrowKeys(through:focus:)`, columns use `.focusSection()`, forms answer `escape()` in their model.
- An icon that is the whole label of a button is never `accessibilityHidden`, because that hides the focus from VoiceOver too.
- Tell people about a key where they would need it: in the help text of a dial, and once in the settings of Search.

## Customization

Every component has a page in Settings with a live preview, where it shows, and its own options. Right-clicking a tile leads there.

- Options live in `XOptions` in the component's folder, saved as `preferences.values.xOptions`. Each one needs a default that suits most people. Dictionaries start empty.
- Offer a choice only when people really differ: which things to show, in what order, in what unit, and what the closed notch says. Around three to seven options. Never offer a choice to avoid making a decision.
- Layout stays ours. A component's options change content, not margins, fonts or colours, so no combination can look broken. How things look is chosen once, in Appearance.
- The change shows in the preview at once. Nothing needs a restart or a save button.
- Common choices are also reachable on the tile itself.
- While closed, a component shows only what it is told to. If it is not in `compactOrder`, it does no work for the closed notch.

## Appearance

One page for all of jpy, with three finished looks to start from: Original, Mono and Accent. A look only fills in the choices below it.

- Choices: colours (each its own, one for all, none), white while closed, letters, and for displays without a camera the surface and the shape. Sizes, spacing and motion are not looks.
- Next to a camera jpy is black and notch shaped, whatever people choose.
- Components take part by using `Theme` and `ActivityID.tint`, never a raw colour. Nothing else is needed, and no component has a case of its own.
- `Theme` colours are looked up where they are drawn. Inside a component its own hue is its identity and follows the choice. Red and orange from elsewhere are warnings and stay. If the identity is given a warning's colour, that warning takes the other one.
- Data keeps its colours: calendars, picked colours, app icons, and the colour someone gave a date.
- Any colour is allowed. One that is too dark is lightened until it has 4.5:1 on the lightest part of a tile. `AppearanceTests` computes this for both surfaces.
- AppKit does not know the environment. Text views get theirs with `setSignal(_:in:)`.
- There is no translucent surface, because text on it depends on what is behind it.
- Clock format and first weekday come from macOS.
- Letters are rounded or standard. Monospaced ones are an eighth wider and cut off names in half tiles. Digits have equal widths anyway.

## Signature pieces

- **Timer:** a straight tape measure you drag, with a fixed centre needle.
- **Calendar:** a week strip above the next events, with a line for now.
- **Weather:** one temperature and a range line for the coming hours.
- **System:** one hero reading per resource, with a plain area graph and the top three apps.
- **Agents:** remaining limit as the hero, with daily bars.
- **Shelf:** real thumbnails in a row, on the tile.
- **Mirror:** the whole picture, as a call shows it. Filling the tile is a choice, because on a whole page it cuts off the head.
- **Clipboard and Search:** the panel grows to 372 points. Search field on top, list left, preview right, key hints along the bottom. Row anatomy never changes: icon, title, detail, shortcut. Before you type, Search is the launcher: a grid of every component, the last used first, and the last two other things under it.

## Mark

A lowercase j whose dot is the notch. Black on orange `FF6B2C` for the icon, single colour everywhere else.
