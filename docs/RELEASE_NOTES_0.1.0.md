The first version of jpy. It turns the notch of your Mac into a small panel with your day, your clipboard and your tools in it. It is free and open source.

## What it does

- **Point at the notch and it opens.** Move away and it closes. While closed it can show a running timer or your next meeting. On a Mac without a notch, jpy draws a small black island at the top of the screen.
- **You choose what is in it.** Calendar, Weather, Timer, Tasks, Clocks, Notes, Countdowns, Agents, Teleprompter, Pull requests, Script, Shelf, Clipboard, System, Mirror, Tools, Windows, Devices and Capture. A component you do not use does no work.
- **Search** (⌥Space) opens apps, finds files, works out sums, units and currencies, and pastes your snippets.
- **Clipboard** (⇧⌘V) keeps what you copy and finds the words inside images. Copies that password managers mark as private are skipped.
- **Capture** takes the text out of any picture or video on screen, reads QR codes and makes screenshots.
- **Agents** shows what is left of your Codex and Claude Code limits, and which session waits for you.
- **Setups** keep a whole arrangement under a name, such as Work or Travel.
- **Any component opens in a window of its own**, from Search or with a shortcut.

[Every component, with pictures](https://github.com/DevSingularity/jpy/blob/main/docs/COMPONENTS.md)

## Install

You need macOS 14 or later, on a Mac with Apple silicon or Intel.

1. Download `jpy-0.1.0.dmg` below, open it and drag jpy to Applications.
2. Open jpy from there. macOS refuses the first time, because Apple has not checked this app.
3. Click **Done**. In **System Settings**, **Privacy & Security**, scroll down and click **Open Anyway** next to jpy.

Allow it only if you trust the source. You can also [build it yourself](https://github.com/DevSingularity/jpy#build-it-yourself). `SHA256SUMS` lets you check the download.

## Your data

jpy has no server, no account and no analytics. Your things stay on your Mac. The [README](https://github.com/DevSingularity/jpy#privacy) lists every address jpy contacts, everything it saves, and what each permission is for. All permissions are optional.

## Good to know

- This is an early version. I have used it by hand on one MacBook with a notch and macOS 26.
- Not tried with a real account yet: Google Calendar, Todoist, TickTick, Linear and GitHub.
- Not tried by hand yet: the teleprompter with your voice, Apple Shortcuts, the camera in Mirror, connecting headphones, locking the keyboard, scenes of windows, and waiting sessions of Codex.
- After an update, macOS forgets that jpy may use Accessibility, and it can forget Screen Recording too. Remove jpy from that list and add it again. jpy tells you when this happens.
- jpy never updates itself. **Check for updates** in Settings opens the page with the new version.

Something wrong? [Tell me what happened](https://github.com/DevSingularity/jpy/issues).

Weather data by [Open-Meteo.com](https://open-meteo.com/), under CC BY 4.0. Air quality data by [CAMS](https://atmosphere.copernicus.eu/). Exchange rates by the [European Central Bank](https://www.ecb.europa.eu/).
