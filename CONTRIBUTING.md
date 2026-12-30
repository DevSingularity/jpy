# Contributing

Thank you for looking. Bug reports, fixes and new components are all welcome. For anything large, open an issue first, so we agree on it before you spend a weekend.

## Set up

You need macOS 14 or later and the Command Line Tools with the macOS 26 SDK. Xcode is optional.

```sh
scripts/test.sh                       # all tests
scripts/test.sh --filter NotesTests   # one suite
scripts/render.sh                     # every screen as a PNG in evidence/
scripts/package.sh                    # dist/jpy.app
scripts/screenshots.sh                # the pictures in docs/images
```

After a macOS update, or a change in `Notch`, `Standalone` or `Quick`, run `scripts/livecheck.sh`. It drives the real windows far outside your displays.
`scripts/livecheck.sh --measure` prints what jpy costs: processor, memory, and the time it takes to open.

For a plain `swift build`, run `source scripts/env.sh` first. It picks an SDK that works with the Command Line Tools.

To run the app with sample data instead of your own:

```sh
source scripts/env.sh
swift run jpy --demo
```

## Where things are

| Folder in `Sources/JPYKit` | What is in it |
|---|---|
| `Activities` | One folder for each component |
| `Core` | The component contract, preferences, connections |
| `Design` | Colours, type and shared controls |
| `Notch` | The panel itself: opening, closing, pages |
| `Quick` | Search |
| `Settings`, `Welcome`, `App` | The windows around it |

## How a component is built

Notes is a good one to read. It is small and has no network or permissions. Everything it owns is in `Sources/JPYKit/Activities/Notes`.

**1. The model** does the work. It follows `ActivityModel` in `Core/Activity.swift`:

```swift
@MainActor @Observable
final class NotesModel: ActivityModel {
    var compact: CompactItem? { nil }       // what the closed notch shows, nil for nothing
    func start() { ... }                    // someone uses it: load the notes
    func setVisible(_ visible: Bool) { ... } // on screen or not: save when it goes away
    func stop() { ... }                     // removed: save and let go of everything
    func loadDemo() { ... }                 // fixed sample notes, never touches the disk
}
```

A component nobody uses is never started. `start()` must be cheap and must never ask for a permission. Anything that samples does it only while visible, or while the person chose to show it in the closed notch. `DevicesModel` is a good example of that.

**2. The options** are a small struct where every value has a default:

```swift
struct NotesOptions: Codable, Equatable {
    var textSize = TextSize.standard
    var counter = Counter.words
    var checksSpelling = false
}
```

They are saved for you as `preferences.values.notesOptions`.

**3. The view** draws a `Tile`, and gets a size: `.half` when it shares a page, `.full` when it has one to itself. When there is nothing to show it uses `Notice`, which says what happened and offers the next step:

```swift
Notice(symbol: "exclamationmark.triangle.fill", title: "Could not read this note", message: message,
       actionTitle: "Try again", action: model.retryLoad)
```

**4. The settings** are sections for a form, bound straight to the options:

```swift
Toggle("Check spelling", isOn: $preferences.values.notesOptions.checksSpelling)
```

**5. Register it.** The compiler points at most of these once you add the case:

- `Core/Activity.swift`: a case in `ActivityID`, with its title, symbol, colour, category and one line summary. Add it to `closedChoices` if it has something to show while closed.
- `Core/Preferences.swift`: its options.
- `Core/Services.swift`: the model, and its view.
- `Settings/ComponentSettings.swift`: its settings.
- `Welcome/Welcome.swift`: the need it serves, if it fits one.
- `Support/Info.plist`: a plain sentence for each new permission.

**6. Test it** in `Tests/JPYKitTests`. Pass in the folder, clock or network, so a test never touches real data. `NotesTests.swift` works in a temporary folder, and checks that demo mode writes nothing.

**7. Show it.** Add it to [docs/COMPONENTS.md](docs/COMPONENTS.md) and to the list in `scripts/screenshots.sh`.

## Design rules

[docs/DESIGN.md](docs/DESIGN.md) has all of them. These come up most:

- The panel is pure black, like the notch. Light and colour live on the tiles.
- One colour for each component, used for data and not for decoration.
- One big fact on a tile, readable in under a second.
- Ready, loading, empty, permission needed and failed each get a proper state. Never show a made up number.
- An option has to earn its place. Offer one only when people really differ.
- Plain words, sentence case. A button with only an icon needs an accessibility label.

## Look at it

Run `scripts/render.sh` and open the pictures of your component in `evidence/`: `solo-<name>.png` for the tile and `settings-<title>.png` for its settings. They are drawn off screen from sample data, so they need no permissions and show nothing of yours. They cannot show hovering, dragging or a real permission prompt, so try those in the app.

## Before you open a pull request

- `scripts/test.sh` passes.
- You looked at the pictures, and at the change in the app.
- It does one thing, and says which problem it solves.
- It adds no packages. jpy uses only what comes with macOS.
- The code is yours to give. Do not copy code, artwork or designs from other apps.
- It says what you could not test. That is fine, as long as I know.

Your contribution is shared under the [MIT licence](LICENSE).
