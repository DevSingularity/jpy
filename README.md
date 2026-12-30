# jpy

jpy turns the notch of your Mac into a small panel with your day, your clipboard and your tools in it. It is free and open source.

![The open panel with a calendar and the weather side by side](docs/images/open.jpg)

Point at the notch and it opens. Move away and it closes. While it is closed it can still show a running timer or your next meeting. On a Mac without a notch, jpy draws a small island at the top of the screen.

![The closed notch with a running timer, and the calendar in a bubble beside it](docs/images/closed.jpg)

## What you can use it for

- **Get through the day.** See your next event and join the call, tick off tasks from Reminders, Todoist or Linear, check the weather, run a timer or a focus session, count the days to a date.
- **Keep things at hand.** Find anything you copied, park files on a shelf and drag them out later, write notes and checklists.
- **Find and do things quickly.** Press ⌥Space to open apps, find files, do sums and run commands.
- **Work across time zones.** Compare working hours and find a time that suits both sides.
- **Look after your Mac.** See what uses the CPU, memory, energy, disk and network, check the battery of your headphones and mouse, keep the Mac awake, snap windows into place.
- **Speak on camera.** Read a script right under the camera, and check your picture first.
- **Code with agents.** See how much of your Codex and Claude Code limits is left.

You choose what is in it. A component you do not use does no work. [docs/COMPONENTS.md](docs/COMPONENTS.md) shows every one, with its options.

This is an early version. Following your voice in the teleprompter, the camera, and real Todoist and Linear accounts have not been tried by hand yet. If you try them, [tell me what happened](https://github.com/DevSingularity/jpy/issues).

## Install

You need macOS 14 or later.

1. Download the disk image from [Releases](https://github.com/DevSingularity/jpy/releases). If the page is empty, the first release is not out yet, and you can [build jpy yourself](#build-it-yourself).
2. Open the disk image and drag jpy to Applications.
3. Open jpy. The first time, macOS will refuse.

macOS refuses because jpy is not notarized, which means Apple has not checked it. If you trust the source, allow it once:

1. In the warning, click **Done**. Do not move jpy to the Trash.
2. Open **System Settings**, then **Privacy & Security**, and scroll down to **Security**.
3. Next to the message about jpy, click **Open Anyway**.
4. Confirm with **Open Anyway** or **Open**, and your password or Touch ID if macOS asks.

After that it opens like any other app. If you do not want to allow it, build it yourself: an app built on your own Mac does not get this warning.

If you open jpy straight from the disk image or your downloads, it offers to copy itself to Applications. It never replaces a newer copy, and an older one goes to the Trash only if you agree. macOS may refuse once more when the copy opens for the first time. Allow it the same way.

## Update

In Settings, under **General**, click **Check for updates**. You can also have jpy look once a week, which is off until you turn it on. jpy shows what is new and opens the release page. It never downloads or installs anything itself.

To update, quit jpy, drag the new one to Applications and choose **Replace**. macOS may ask you to allow it again, as it did the first time.

Because jpy is not notarized, macOS also forgets some permissions after an update. Accessibility is the confusing one: the list still shows jpy as allowed, but it is not. Remove jpy from the list with the minus button, then add it again. jpy tells you when this happens.

## Uninstall

1. In Settings, under **General**, click **Erase everything**. This removes your settings, focus times, notes, scripts, countdowns, shelf, clipboard history and tokens, and stops jpy from opening at login. jpy then quits.
2. Drag jpy from Applications to the Trash.

If you added the command for Claude Code limits, take it out of your Claude Code settings too. It writes a small file to the same folder.

Is the app already gone? Delete `~/Library/Application Support/jpy`, delete the entries called `dev.devsingularity.jpy` in Keychain Access, and run this in Terminal:

```sh
defaults delete dev.devsingularity.jpy
```

macOS keeps its own list of permissions. To clear jpy from it, run `tccutil reset All dev.devsingularity.jpy`.

## Open it

- Point at the notch, click it, or swipe down on it with two fingers.
- Swipe sideways with two fingers to change pages.
- Right-click a component to change or remove it.
- Press ⌥Space for search and ⇧⌘V for clipboard history. You can change both.

jpy has no Dock icon. Settings and Quit are in its menu bar icon.

## Permissions

Every macOS permission here is optional and belongs to one feature. Say no and the rest still works.

| Permission | Used for |
|---|---|
| Calendar | Showing your events and adding the ones you type |
| Reminders | Showing, adding and completing tasks |
| Camera | Mirror, only while it is on |
| Microphone, Speech Recognition | Teleprompter, only when it follows your voice, on this Mac. The microphone is on from when you press play until you pause or close the script |
| Accessibility | Moving windows, pasting into the app you are in, and replacing the system volume and brightness display |
| Clipboard | History, kept unencrypted on this Mac. Newer versions of macOS may ask about this |

## Privacy

jpy has no server, no account and no analytics. These are all the addresses it contacts itself:

| Address | When | What is sent |
|---|---|---|
| `api.open-meteo.com` | You use Weather | The coordinates of the chosen city. Until you choose, that is the city your time zone is named after |
| `geocoding-api.open-meteo.com` | You search for a city | The text you typed |
| `api.todoist.com` | You connected Todoist | Your token, filters, and the tasks you add or complete |
| `api.linear.app` | You connected Linear | Your token, issue queries, and the issues you add or change |
| `api.github.com` | You check for updates, or turned on the weekly check | Nothing about you, only a question for the newest version of jpy |

<!-- Pull requests: add GitHub's address here when it is ready. -->

Like any server, each of them also sees your IP address. Weather is on the first page to begin with. Remove it and jpy stops asking for it.

- **Other apps.** A web search, a link or a meeting opens in your browser or its own app, only when you choose it. The search site gets what you typed. macOS syncs Calendar and Reminders itself.
- **Tokens** are kept in the macOS Keychain.
- **Clipboard history** is in a folder only your account can open, and is left out of backups. Copies that password managers mark as private are skipped, and you can name apps to ignore.
- **Notes, scripts, countdowns, snippets, search links, what you pick in Search, tasks not sent yet and the shelf** are plain files in `~/Library/Application Support/jpy`. jpy never uploads them, but your backups include them.
- **Agents** reads the logs of Codex and Claude Code on this Mac and sends nothing. If you turn on "Follow sessions live", you can add lines to the settings of either tool, which tell jpy when a session waits for you. jpy only watches and cannot allow or deny anything. Remove the lines in Settings before you delete jpy.

## Build it yourself

You do not need Xcode. The Command Line Tools with the macOS 26 SDK are enough, and there are no other dependencies.

```sh
xcode-select --install    # if you do not have them yet
git clone https://github.com/DevSingularity/jpy.git
cd jpy
scripts/package.sh        # makes dist/jpy.app
open dist/jpy.app
```

Want to change something? Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE). Weather data by [Open-Meteo.com](https://open-meteo.com/), under CC BY 4.0.
