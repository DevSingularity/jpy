# jpy

Your Mac's notch, put to work. Hover over it and it opens into calendar, weather, timers, a file shelf, coding agent usage, system stats and a mirror. Move away and it closes.

Free, open source, no account, no tracking.

## What it does

- **Calendar:** your week and what is next.
- **Weather:** now and the coming hours, for any city.
- **Timer and stopwatch:** drag the tape to set a time. The countdown stays in the notch.
- **Shelf:** drop files, links or text on the notch, drag them out later. Files stay where they are.
- **Agents:** Codex and Claude Code limits and daily tokens, read from local logs.
- **System:** what is using your CPU, memory, energy, disk and network.
- **Mirror:** a quick look through your camera, off until you start it.
- **Alerts:** volume, brightness and charging, shown in the notch.

Pair any two on a page, swipe between pages, and pin shortcuts to the header. Macs without a notch get a small island at the top of the screen.

## Install

You need macOS 14 or later.

1. Download the disk image from [Releases](https://github.com/DevSingularity/jpy/releases) and drag jpy to Applications.
2. Open it. The app is not notarized by Apple, so macOS blocks it the first time. Go to System Settings, Privacy & Security, and choose Open Anyway.

## Permissions

jpy asks only when you use the feature.

| Permission | Used for |
|---|---|
| Calendar | Showing events |
| Camera | Mirror, only while it is on |
| Accessibility | Optional, to replace the system volume and brightness display |

The only network requests go to [Open-Meteo](https://open-meteo.com/), with the coordinates of the city you chose or the text you search for.

## Build

Xcode is optional. The Command Line Tools are enough.

```sh
scripts/test.sh      # tests
scripts/render.sh    # every screen as PNG in evidence/
scripts/package.sh   # dist/jpy.app
```

Read [docs/DESIGN.md](docs/DESIGN.md) before changing the interface.

## License

[MIT](LICENSE). Weather data by Open-Meteo.com, under CC BY 4.0.
