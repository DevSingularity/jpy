The first version of jpy. It turns the notch of your Mac into a small panel with your day, your clipboard and your tools in it. It is free and open source.

## What it does

- **Point at the notch and it opens.** Move away and it closes. While closed it can show a running timer or your next meeting. On a Mac without a notch, jpy draws a small black island at the top of the screen.
- **You choose what is in it.** Calendar, Weather, Timer, Tasks, Clocks, Notes, Countdowns, Agents, Teleprompter, Shelf, Clipboard, System, Mirror, Tools, Windows and Devices. A component you do not use does no work.
- **Search** (⌥Space) opens apps, finds files, works out sums and units, and pastes your snippets.
- **Clipboard** (⇧⌘V) keeps what you copy and finds the words inside images. Copies that password managers mark as private are skipped.
- **Setups** keep a whole arrangement under a name, such as Work or Travel.
- **Any component opens in a window of its own**, from Search, a shortcut or a link.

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

- This is an early version.
- **Pull requests** and **Script** are in the Library, but still empty.
- Not tried by hand yet: the teleprompter following your voice, the camera, and real Todoist and Linear accounts.
- After an update, macOS forgets that jpy may use Accessibility. Remove jpy from that list and add it again. jpy tells you when this happens.
- jpy never updates itself. **Check for updates** in Settings opens the page with the new version.

Something wrong? [Tell me what happened](https://github.com/DevSingularity/jpy/issues).

Weather data by [Open-Meteo.com](https://open-meteo.com/), under CC BY 4.0.
