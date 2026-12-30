# How fast jpy is

What people wait for, what it cost before and after the work of 30 December 2026, and how it stays that way.

## Check it

```sh
scripts/speed.sh                 # fails when a wait has clearly grown, half a minute after the build
scripts/livecheck.sh --speed     # nearly every number below, in a release build
scripts/measure.sh               # launch, best of ten
```

`scripts/speed.sh` counts instructions instead of milliseconds. On a busy Mac the same click took between 24 and 85 ms, because macOS slows its cores and shares them, but always between 160 and 175 million instructions. Launch varies by three percent. The limits are about a fifth above today's numbers. It also types into Search and the clipboard history before they are drawn, and watches what is drawn again while they close.

When it fails, `scripts/livecheck.sh --speed` shows where. When the growth is worth it, raise the limit in the same commit and say why. Counts change with macOS and the SDK, so set the limits again after either. A virtual Mac counts no instructions, so there the time is compared with work of a known size, and the limits are wider.

## The five waits

Millions of instructions on the main thread, for launch on all threads. The M5 these come from does 2 to 17 million in a millisecond, depending on how busy it is.

| | Before | After | Limit |
|---|---|---|---|
| From launch to a notch that answers | 736 | 735 | 850 |
| From a click to the open panel, longest frame | 170 | 163 | 195 |
| From the shortcut to Search, longest frame | 215 | 198 | 240 |
| Typing "report" in Search, 500 apps and 200,000 files | 866 | 420 | 500 |
| 120 steps through a history of 20,000 copies | 1104 | 1023 | 1250 |

And one that is not a time: a letter typed right after the shortcut was lost until the field was drawn, and opened again within a third of a second, Search took no keys at all. Now the panel takes the keyboard first and keeps what is typed for the field.

## Everything else that was measured

Both builds one after the other on a quiet Mac.

| | Before | After |
|---|---|---|
| Close Search, waiting for the window server | 411 ms | 33 ms |
| Close the clipboard history, the same | 440 ms | 34 ms |
| Close Search, main thread work of one moving frame | 26 M | 7 M |
| A new copy, with 20,000 kept | 7.1 ms, 83 M | 2.0 ms, 27 M |
| Open the history, before it is drawn | 4.0 ms, 53 M | 0.4 ms, 9 M |
| Load the history at launch, longest visit to the main thread | 6.7 ms, 70 M | 0.9 ms, 15 M |
| A key in Search, middle | 59 M | 40 M |
| A key in Search, slowest: the first, which swaps the launcher for results | 21 ms, 214 M | 17 ms, 211 M |
| From a key to files, with an index that answers in 30 ms | 108 ms | 79 ms |
| Reading 300 answers from Spotlight | about 300 ms | 3 ms |
| Scroll the history, middle and longest frame | 2.1 and 3.9 ms | 1.2 and 5.7 ms |

On a Mac so busy that its cores ran at a third of their speed, a new copy took 23 ms before and 9 ms after.

## Motion

Opening, closing and turning to a page, for each of the 18 components on a page of its own, in the release build. The new motion scales the whole page with the shape.

| | First frame | Moving frames | Late at 120 Hz | Late at 60 Hz |
|---|---|---|---|---|
| Open | 5 ms, 53 M | about 37, mostly under 1 ms | 1 | 0 |
| Close | 5 ms, 19 M | about 41, mostly under 1 ms | 0 | 0 |
| Turn | 16 ms, 90 M | about 17, mostly under 1 ms | 1 | 0 |

The late frame is the one that makes the page. Scaling itself drops none. On a busy Mac it is 2 to 5 late frames at 120 Hz and up to 3 at 60 Hz, again only at the start. Tasks is the most expensive page to turn to, 165 M, because each row carries its own menu.

Moving a layer is free, and drawing it again is not. Before, the tile behind the search field was drawn again for every frame while the panel closed. The new motion ended that, but then AppKit drew the grey words in the field again each time. SwiftUI draws them now, once. No component has such a layer, and at rest none draws more than its clock.

## On the main thread

The source was searched for reads, decoding, pictures, date formats, regular expressions and processes. Processes (`system_profiler`, `nettop`, `ditto`, `unzip`), pictures, the history and the index of apps run elsewhere. What stays is small and happens once: preferences, the shelf, the open note and the files of Search, all read at launch. Icons are kept once asked for, now also when there is none.

## What others do

- Apple calls a wait noticeable from 50 to 100 ms, reports a hang from 250 ms, and gives a frame 16.7 ms at 60 Hz and 8.3 ms at 120 Hz. Its advice is to fix hangs first and to keep work that draws nothing off the main thread. ([Hangs](https://developer.apple.com/documentation/xcode/understanding-hangs-in-your-app), [hitches](https://developer.apple.com/documentation/xcode/understanding-hitches-in-your-app), [responsiveness](https://developer.apple.com/documentation/xcode/understanding-user-interface-responsiveness))
- Raycast keeps its window ready but invisible, and wrote its own index of files instead of asking Spotlight. ([Write-up](https://www.raycast.com/blog/a-technical-deep-dive-into-the-new-raycast)) jpy draws the first page once where nobody sees it. An index of its own would cost memory and work all day, and Spotlight answers in 30 to 60 ms once its answers are read the right way.
- Maccy waits 200 ms after each key before it searches. jpy ranks 20,000 copies in 2 to 8 ms off the main thread, so it does not wait.
- Nothing first-hand about the speed of Alfred, Ghostty or Ice was found that applies here.

## Not proven

- Everything runs in windows far outside the displays, so these are times of the main thread, not frames counted on glass. What the window server and the graphics chip add is not in them, and waiting for the window server may take longer there than on a display.
- The keyboard is a stand-in. Early letters were typed into the real panel, but not by a hand on a real shortcut.
- Files were 200,000 made-up names. The gain in reading Spotlight was measured on system folders.
- All numbers come from one M5.
- The limits for a virtual Mac were tried here with the counter switched off, not on GitHub.
