# jpy

jpy turns the notch of your Mac into a small panel with your day, your clipboard and your tools in it. It is free and open source. It does not control music.

![The open panel with a calendar and the weather side by side](docs/images/open.jpg)

Point at the notch and it opens. Move away and it closes. While it is closed it can still show a running timer or your next meeting. On a Mac without a notch, jpy draws a small black island at the top of the screen.

![The closed notch with a running timer, and the calendar in a bubble beside it](docs/images/closed.jpg)

## Who it helps

I made it for people who live by a calendar, copy and paste all day, sit in calls, work with people in other time zones, or code with Codex or Claude Code. You choose what is in it. A component you do not use does no work.

This is an early version. See [what is not there yet](#not-there-yet) before you rely on it.

## Install

You need macOS 14 or later, on a Mac with Apple silicon or Intel.

1. Download the disk image from [Releases](https://github.com/DevSingularity/jpy/releases). If the page is empty, the first release is not out yet, and you can [build jpy yourself](#build-it-yourself).
2. Open it, drag jpy to Applications, and open jpy from there. macOS refuses the first time.
3. Click **Done** in the warning, not **Move to Trash**. In **System Settings**, **Privacy & Security**, scroll down and click **Open Anyway** next to jpy, then confirm.
4. A window called Welcome opens. It asks what you want jpy for, which permissions you give, whether it keeps what you copy, and whether it opens at login. You can eject the disk image now.

macOS refuses because jpy is not notarized, which means Apple has not checked it. Allow it only if you trust the source. An app you build on your own Mac does not get this warning.

### Try it in a minute

- **Drag a file to the notch** and let go. Go to another folder or app, open the notch, and drag the file out there.
- **Copy two things**, then press ⇧⌘V. Both are there, and so is what you copy from now on.
- **Press ⌥Space**, type "timer 10" and press Return. The time left stays beside the camera.

## Components

| Your day | |
|---|---|
| **Calendar** | Your week, the next event, and a button to join the call |
| **Weather** | Now and the coming hours or days, for any city |
| **Timer** | Timer, stopwatch and focus rounds |
| **Tasks** | Today's list from Reminders, Todoist, TickTick and Linear |
| **Clocks** | Other time zones, and a time that suits both sides |
| **Notes** | Quick notes and checklists |
| **Countdowns** | The days until a date, or since one |
| **Work** | |
| **Agents** | What is left of your Codex and Claude Code limits, which projects used them, and your sessions of the last day |
| **Teleprompter** | Your script right under the camera |
| **Pull requests** | Reviews waiting for you, and whether your checks pass |
| **Script** | The output of your own commands, and how far other programs are |
| **Your Mac** | |
| **Shelf** | Park files, links and text, then drag them out |
| **Clipboard** | What you copied, ready to paste again |
| **System** | What uses your CPU, memory, energy, disk and network, and how fast your connection is |
| **Mirror** | A quick look at yourself before a call |
| **Tools** | Keep awake, dark mode, pick a colour, mute or choose the microphone, switch the sound output, lock the keyboard to clean it and more |
| **Windows** | Snap windows into place, one or two at a time, and bring all of them back where they were |
| **Devices** | The battery of your headphones, mouse and keyboard, and headphones connected with one click |
| **Capture** | Text, codes and pictures from anywhere on screen |

jpy can also show volume and brightness in the notch instead of the macOS display. Turn on **Show volume and brightness in the notch** in Settings, **Alerts**. It needs Accessibility, the permission for pasting, to handle those keys.

[docs/COMPONENTS.md](docs/COMPONENTS.md) shows every one, with what you can set and what it needs.

## Search and Clipboard

These two can take the place of a few other apps.

![Search](docs/images/search.jpg)

**Search** (⌥Space) opens apps, finds files in your home folder, does sums, units, currencies, times and dates, translates, pastes your snippets and opens your web links. Give any result a keyword or a shortcut with ⌘K, and add a folder of your own scripts. It also runs your Apple Shortcuts by name. It runs commands too: "timer 10", "task call Sam tomorrow", "note buy milk", "event lunch 1pm tomorrow", "join call", "good morning in german", "20 usd in eur", "port 3000". It can take over your snippets and quicklinks from Raycast. [How it compares](docs/SEARCH_COMPARED.md) also says what it does not do.

![Clipboard history](docs/images/clipboard.jpg)

**Clipboard** (⇧⌘V) keeps the text, links, images, files and colours you copy, finds the words inside images, and pastes into the app in front. ⌘J pastes a copy in another form, such as a link without its tracking or a text in another language, and ⌘D chooses several copies to paste together. Some apps use the same keys to paste without formatting. Choose others in Settings, **Shortcuts**.

With Tools and Windows, that covers the everyday part of a launcher, a clipboard manager, a snippet app, a window manager and a keep awake app.

## Setups

A setup keeps your pages, header, closed notch and options under a name, such as Work, Recording or Travel. Change something and the setup in use follows. Switch from the menu bar icon or in Settings, or let a setup come by itself with an external display or at set hours on weekdays. The one before comes back after that. When a display goes, jpy waits a quarter of a minute first, in case it is only slow to wake.

You can export one as a file to share. Names, places, commands, shortcuts, tokens, notes, copies and device names stay out of it.

## Windows of its own

![Clocks in a window of its own](docs/images/window.jpg)

A component does not need a place in the notch. Open it from Search, with its own shortcut, with the window button in the notch, or, for all but Script, with a link such as `jpy://open/clocks`. Escape or a click elsewhere closes the window, and the pin keeps it open.

## Open it

- Point at the notch, click it, or swipe down on it with two fingers.
- Swipe sideways to change pages, and up to close it.
- Drag a file close to the closed notch, and it grows so you can drop the file on it.
- Right-click a component to customize or remove it.
- In full screen it hides, and comes back when a meeting starts or a timer ends.
- On a display without a notch it can tuck away while it has nothing to show. Settings, **General**.
- Change the colours and letters in Settings, **Appearance**.

jpy has no Dock icon. Settings and Quit are in its menu bar icon. If the menu bar has no room for the icon, open jpy again from Applications and Settings opens.

## Privacy

jpy has no server, no account and no analytics. These are all the addresses it contacts itself:

| Address | When | What is sent |
|---|---|---|
| `api.open-meteo.com` | Weather is on screen, or you show it while closed | The coordinates of the chosen city. Until you choose, that is the city your time zone is named after |
| `air-quality-api.open-meteo.com` | You turned on air quality, and Weather is on screen | The same coordinates |
| `geocoding-api.open-meteo.com` | You search for a city | The text you typed |
| `api.todoist.com` | You connected Todoist | Your token, filters, and the tasks you add, complete or move |
| `api.ticktick.com` | You connected TickTick | Your token, dates to look between, and the tasks you add, complete or move |
| `api.linear.app` | You connected Linear | Your token, issue queries, and the issues you add, complete or move |
| `api.github.com` | You connected GitHub, and Pull requests is on screen or shows while closed | Your token or the login of GitHub CLI, and searches for your pull requests, with the owners and repositories you named |
| `mensura.cdn-apple.com` | You press **Start** or **Test again** in System's speed test, or run "speed test" from Search or a shortcut | Data without a meaning, back and forth for up to a minute, by a tool that macOS brings along. It is a server of Apple, and it can send the test to another one nearby |
| `api.github.com` | You check for updates, or turned on the weekly check | Nothing about you, only a question for the newest version of jpy |
| `www.ecb.europa.eu` | The first time each day you ask Search for a currency, and again if that failed | Nothing about you or your question, only a request for the exchange rates of the day |

Each of them also sees your IP address, as any server does. Weather is on the first page to begin with, and asks when you open that page. Remove it and jpy stops asking for it. A command you save in Script may contact whatever you tell it to. Feedback opens a page on `github.com` in your browser, with your text in its address, only when you click **Continue on GitHub**. A web search, a link, a copied address or a meeting opens in your browser or its own app, only when you choose it. macOS syncs Calendar and Reminders itself. macOS also translates, on this Mac, so your words stay here. It downloads a language from Apple when you say so, and Apple may count which languages jpy translates, but not the text. If you turned on Apple Intelligence, Apple's model rewrites copies on this Mac too, only when you ask for it.

These are all the places it keeps something:

| Where | What |
|---|---|
| `~/Library/Application Support/jpy` | Notes, unless you choose a folder for them, scripts, countdowns, the shelf and its own copies, the last pictures you captured, clipboard history, snippets, links, drafts of both, what you pick in Search, tasks not sent yet, feedback you have not sent yet with its pictures and videos, token counts, Claude Code limits and the last exchange rates. If you go back to an older jpy, also a copy of what the newer one wrote. If you open a backup, also one of what was there before |
| `~/Library/Preferences/dev.devsingularity.jpy.plist` | Your settings, setups and saved commands, connected accounts without their tokens, window places, the scenes of Windows (which apps, where their windows stand, and your displays, never a title), picked colours, 90 days of focus time, the running timers with their names, how fast your devices use their battery, the result of your last speed test, and small things such as the last update check |
| Keychain, `dev.devsingularity.jpy` | Your Todoist, TickTick, Linear and GitHub tokens. If you use the login of GitHub CLI, jpy keeps it in memory only and saves it nowhere |
| `~/Pictures/jpy` | Zips, pictures and smaller files you made with the shelf, and copied images you saved with **Save in Pictures**. jpy never deletes these |
| Claude Code's own folder | Only if you run the command for its limits: a small script, the limits of an account you added, a copy of your old status line, and one entry in `settings.json` |
| The settings of Claude Code and Codex | Only if you add the lines for following sessions live: jpy's own hooks, and one copy of the file as it was. **Remove from Claude Code** and **Remove from Codex** take both out |

Only your account can open the first folder, but nothing in it is encrypted. Clipboard history and the pictures from Capture are left out of Time Machine, the rest is not. Copies that password managers mark as private are skipped, and you can name apps to ignore. Agents only reads the logs of Codex and Claude Code on this Mac and sends nothing. If you follow sessions live, both tools also tell jpy what a session does, over a connection that stays on this Mac. jpy keeps the folder and the state of a session in memory, and none of what you or the tool wrote.

### Permissions

Each one is optional and belongs to one feature. Say no and the rest still works.

| Permission | Used for |
|---|---|
| Calendar | Showing your events and adding the ones you type. Timer needs it only if you keep focus rounds in your calendar, and then only to add events |
| Reminders | Showing, adding, moving and completing tasks |
| Camera | Mirror, only while it is on |
| Microphone | Teleprompter, only when it moves while you speak or follows your voice, on this Mac |
| Speech Recognition | Teleprompter, only when it follows your voice, on this Mac |
| Bluetooth | Connecting headphones and speakers. macOS asks when you first press **Connect** in Devices, not before |
| Accessibility | Moving windows, pasting into the app in front, replacing the system volume and brightness display, and locking the keyboard while you clean it. macOS 27 calls it Device Control and Data Access, and macOS 27.3 System & App Protection Override |
| Screen Recording | Capture, only when you use it |
| Paste from Other Apps | Clipboard. Newer versions of macOS may ask at your first copy. Set jpy to **Allow** in System Settings, because a yes in the question covers one copy only |
| Downloads folder | Showing downloads on the shelf, once you turn them on |

## Not there yet

- Not notarized, and no Homebrew.
- No music controls and no notifications from other apps.
- **Not tried with a real account yet:** Todoist, TickTick, Linear and GitHub, and the login of GitHub CLI. They are tested with made-up answers only.
- **Not tried by hand yet:** the teleprompter with your voice, Apple Shortcuts, the camera in Mirror, and following live sessions of Codex. If you try any of these, tell me what happened: in Settings, **General**, or under **Help** in the menu bar icon, jpy has a place for feedback with pictures and videos.

[docs/ROADMAP.md](docs/ROADMAP.md) says what comes next and why.

## Update

In Settings, **General**, click **Check for updates**, or let jpy look once a week. It opens the release page and never installs anything itself. Quit jpy, drag the new one to Applications and choose **Replace**. If you open a newer jpy while an older one runs, the older one saves and quits. macOS may ask you to allow it again.

Because jpy is not notarized, macOS also forgets Accessibility after an update, while its list still shows jpy as allowed. Remove jpy from the list with the minus button, then add it again. jpy tells you when this happens.

## Back up, or move to another Mac

In Settings, **General**, click **Save a backup…**. One file holds your settings, notes, scripts, countdowns, saved links, snippets, picked colours and focus times. It is not locked, so keep it somewhere only you can open. Your clipboard history, the shelf, captured pictures, scenes of Windows and connected accounts are not in it.

On the other Mac, open jpy and click **Open a backup…** in the same place. It replaces what is there, after keeping a backup of that in jpy's folder. jpy quits, and you open it again. Then connect your accounts, and allow what General lists. Open only backups you made yourself, because one can hold commands that jpy runs.

## Uninstall

1. Did you run the command for Claude Code limits? In Settings, **Agents**, click **Copy undo** and run it in Terminal first.
2. In Settings, **General**, click **Erase everything**. jpy removes what it keeps, takes its lines out of Claude Code and Codex, stops opening at login and quits. `~/Pictures/jpy` stays.
3. Drag jpy from Applications to the Trash.

Is the app already gone? Delete `~/Library/Application Support/jpy`, delete the entries called `dev.devsingularity.jpy` in Keychain Access, and run `defaults delete dev.devsingularity.jpy` in Terminal. Lines for live sessions do nothing without jpy. To take them out, delete the hooks with `jpy/agents/hook.pl` from `~/.claude/settings.json` and `~/.codex/hooks.json`. To clear jpy from the macOS list of permissions, run `tccutil reset All dev.devsingularity.jpy`.

## Build it yourself

You do not need Xcode. The Command Line Tools with the macOS 26 SDK are enough, and there are no other dependencies.

```sh
xcode-select --install    # if you do not have them yet
git clone https://github.com/DevSingularity/jpy.git
cd jpy
scripts/package.sh        # makes dist/jpy.app, the first time takes some minutes
open dist/jpy.app
```

Want to change something? Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE). Weather data by [Open-Meteo.com](https://open-meteo.com/), under CC BY 4.0. Air quality data by [CAMS](https://atmosphere.copernicus.eu/). Exchange rates by the [European Central Bank](https://www.ecb.europa.eu/stats/policy_and_exchange_rates/euro_reference_exchange_rates/html/index.en.html), free of charge. jpy works out the amounts from them.
