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
| Typing "report" in Search, 500 apps and 200,000 files | 866 | 431 | 500 |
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
| A key in Search, middle | 59 M | 42 M |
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

# Energy, memory and size

What jpy costs while nobody uses it, before and after the work of 30 December 2026.

## Check it

```sh
scripts/livecheck.sh --measure   # wake-ups, memory and a day of use, against their budgets
scripts/livecheck.sh --energy    # every component closed, open, in a window and with the display off
scripts/measure.sh               # also fails when the program grows over 13.5 MB
```

They run real components with an empty home folder and a clipboard of their own. The budgets are in `scripts/livecheck/Energy.swift`. A state over its budget is measured once more before it fails: macOS wakes every app at once now and then, but a forgotten timer is still there the second time.

## Closed, with nobody at the Mac

Release builds, old and new at the same time, 40 seconds each. A wake-up is one time that jpy pulls a processor out of its sleep.

| | Wake-ups a second | Processor | Memory | Budget |
|---|---|---|---|---|
| As it comes | 5.4 → 0.5 | 0.047% → 0.006% | 20 → 13 MB | 1.5, 0.1% |
| Display off, or the Mac locked | 0.4 → 0.1 | 0.004% → 0.001% | 20 → 13 MB | 0.3, 0.05% |
| Nothing on | 0.5 → 0.1 | 0.002% → 0.001% | 19 → 13 MB | 0.3, 0.05% |
| System beside the camera | 2.9 → 0.6 | 0.08% → 0.02% | 20 → 12 MB | |
| A running timer beside the camera | 4.6 → 4.5 | 0.16% | 23 → 16 MB | 9, 0.6% |

Then for an hour, old and new side by side, as it comes:

| | Before | After |
|---|---|---|
| Wake-ups a second | 5.86 | 0.55 |
| Processor | 0.056% | 0.010% |
| Memory at the end | 21.2 MB | 13.4 MB |
| Written to the disk | 0 KB | 0 KB |
| Network connections, looked at six times | none | none |

An AppKit program that only waits also wakes 0.1 times a second, so with nothing on there is nothing left to save. A text that changes every second takes three to seven wake-ups in any app, which is the timer.

What did it:

- **The clipboard** was asked five times a second, day and night. Now that is only for three seconds after a key or a click, then once a second, and after a minute every two seconds. The first copy after a rest can be noticed up to 2.5 seconds later than before. Opening the history looks at once, so nobody finds it missing there.
- **`ImageRenderer.cgImage`** starts the graphics processor, and that wakes the app every three seconds until it quits. jpy did it at launch, for the icon in the menu bar and to draw the panel once ahead.
- **Out of sight** nothing is read for the closed notch: display off, Mac locked, another user, or a full screen app on every display. One place decides, `Preferences.isNotchSeen`.
- **Low Power Mode** makes the closed notch ask less often: System every 15 seconds, Agents every 2 minutes, Pull requests every 15 minutes.
- **A percentage** going over and under ten moved the whole notch. It has room for two digits now.
- **Tolerance** of a tenth lets macOS join wake-ups. Apple asks for that much at least.

## Open

| | Processor | Wake-ups a second | Power | Memory |
|---|---|---|---|---|
| A running timer, in the notch | 5.0% → 0.24% | 73 → 10 | 68 → 2 mW | 107 → 18 MB |
| A running timer, in its own window | 4.8% → 0.17% | 69 → 4 | 69 → 2 mW | 109 → 19 MB |
| System, in its own window | 0.36% | 2.6 → 2.4 | 4.5 mW | 29 → 20 MB |

The seconds of the timer rolled, and its tape was a `Canvas`. A `Canvas` holds 47 MB for the graphics processor while it is on screen, and shapes hold nothing. The seconds swap now, and roll only when somebody changes the time.

All other components take 5 wake-ups a second in the open notch, because it looks where the pointer is, and under 0.6 in a window, except a running stopwatch with 60: it shows tenths. No component wrote to the disk at rest.

## Memory

A fresh jpy took 27 MB in the check and 54 MB in the real app. Nothing leaked. The real one had been used, and what it once needed stayed.

| | Before | After |
|---|---|---|
| Fresh, closed | 22 MB | 13 MB |
| After 18 large pictures were copied | 154 MB | 14 MB |
| After Settings was open | 157 MB | 61 MB |
| After Search | 43 MB | 31 MB |
| After every component had its window | 36 MB | 20 MB |
| After a day of use: 4,000 copies, 35 large pictures, 160 openings, every screen | 267 MB | 73 MB |

In that day the first round, which opens every screen once, ends at 69 MB. The four rounds after it stay between 72 and 74. The budget is 15 MB of growth.

- **Words in pictures.** macOS keeps 75 MB of models in a process that has read one picture, until it quits. Now jpy starts itself a second time to read the picture, and that one ends with its answer. It takes about 0.3 seconds of processor time more for each picture.
- **Freed memory.** macOS keeps most of what an app gives back, for later. `MallocSpaceEfficient` in `Info.plist` makes it return that. [Apple's source](https://github.com/apple-oss-distributions/libmalloc/blob/main/src/malloc.c) calls it the policy of devices with little memory, "that trade some amount of time efficiency for space efficiency". The counts of `scripts/speed.sh` did not change. Raycast and Telegram set it too. A macOS that no longer knows it ignores it.
- **Settings** let go of its window but not of the pictures of every component. SwiftUI still keeps the last closed window until the next one opens.
- **Icons** in Search were kept at the size of the preview, 150 KB each. A row now keeps 9 KB.

`leaks` finds nothing of jpy after that day, and 16 KB that macOS leaks itself.

## Size

| | Before | After |
|---|---|---|
| Program, for each kind of processor | 11.7 MB | 10.3 MB |
| Disk image, both kinds | 10.5 MB | 7.3 MB |

The program got smaller although features came in between. Built for size (`-Osize`), the same code is 11% smaller, and leaving out all names another 13%. `scripts/speed.sh` counts the same as for a build for speed. The disk image is packed with LZMA, which macOS has read since 10.15. "Before" for the disk image is the new content in the old format.

`scripts/package.sh` also leaves `dist/jpy-<version>-symbols.zip`, made with the app. Keep it with each release: with it `atos` turns an address in a crash report into a file and a line.

Most of the program is views, evenly spread, so there is no single thing to take out. The pictures in `docs/images` are not in the app, and its icon is 91 KB.

## What others are criticised for

| Complaint | In jpy |
|---|---|
| Boring Notch: 5% of the battery an hour at rest ([#338](https://github.com/TheBoredTeam/boring.notch/issues/338)), extreme energy use ([#1607](https://github.com/TheBoredTeam/boring.notch/issues/1607)) | 0.5 wake-ups a second at rest, 0.1 with the display off |
| Boring Notch: 284 to 338 MB ([#1637](https://github.com/TheBoredTeam/boring.notch/issues/1637)) | 13 MB fresh, 73 MB after a day |
| Atoll: a whole core, 20% of the battery in an hour ([#641](https://github.com/Ebullioscopic/Atoll/issues/641)), 35 times all other apps together, from background checks that never rest ([#853](https://github.com/Ebullioscopic/Atoll/issues/853)) | One check for each component and state, with the display off as one of them |
| Maccy: memory grows with every copy, up to gigabytes ([#384](https://github.com/p0deje/Maccy/issues/384), [#1240](https://github.com/p0deje/Maccy/issues/1240)) | Pictures stay on disk. 3,000 more copies added 2 MB |
| MeetingBar: high energy at rest ([#655](https://github.com/leits/MeetingBar/issues/655)), gigabytes after days ([#721](https://github.com/leits/MeetingBar/issues/721)) | Calendar sleeps until the next event, and a day of use is a check |
| Ice: the window server grows, blamed on asking for pictures of the screen ([#819](https://github.com/jordanbaird/Ice/issues/819)) | jpy never takes a picture of the screen by itself |

Apple's guidance: [more than one wake-up a second at rest is worth a look, and forgotten timers waste the most](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/Timers.html), and [stop work nobody can see](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/WorkWhenVisible.html).

## Not proven

- The real app was not opened. That Finder hands `MallocSpaceEfficient` to it was not seen, only that a program signed like a release follows it.
- The display never went off by itself while jpy was running, the Mac was never locked and Low Power Mode never on. The check sends the messages macOS would send. When jpy starts with the display already off, it takes it for on until it next goes off.
- What the window server spends on jpy is not counted.
- The day of use took three minutes. Memory after a real day was not measured.
- Mirror was not measured, because it needs the camera, and neither were connected accounts.
- Power is the estimate macOS makes for each process, on one M5.
