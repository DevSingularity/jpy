# Library and connections

jpy is a set of components you choose from, not a fixed set of tabs. A component does one job. A connection brings in data from a service, and a component can use several.

## Rules

- The notch is for what stays in sight, a window for what you need now. Nobody needs every component in the notch, so each one also opens on its own from Search, a shortcut or, except for Script, a link such as `jpy://open/clocks`.
- A component that is not on a page, in the header, shown while closed or in an open window does no work. A timer that is running and a Mac that is kept awake are the exceptions, and Clipboard while one of its shortcuts is set.
- No jpy server and no shared app secrets. A connection either goes through macOS or uses a token you create, kept in the Keychain.
- Each component works or explains itself without a connection.
- Everything is built in. Third-party code is not loaded. The Script component is the way to extend jpy.

## Components

| Component | Why it earns a place | Connects to |
|---|---|---|
| Calendar | Next event, join the call, quick add | macOS Calendar, Google through macOS, calendar links |
| Weather, Timer, Shelf, Agents, System, Mirror | First release | |
| Tasks | Today's list, tick things off | Reminders, Todoist, TickTick, Linear |
| Pull requests | What waits for you, and whether checks pass | GitHub |
| Clipboard | Recent copies, on this Mac only | |
| Notes | Quick notes and checklists that are always there | |
| Clocks | Other time zones, with a planner to find a time that suits both | |
| Tools | Keep awake, dark mode, a clean desktop, pick a colour, mute or choose the microphone, switch the sound output, eject disks, lock the keyboard to clean it, and run your Apple Shortcuts | |
| Teleprompter | Text right under the camera, so your eyes stay on it | |
| Windows | Snap windows, the reason people buy window managers | |
| Devices | Headphones, mouse and keyboard battery before they run out, and headphones back with one click | |
| Countdowns | Days until a launch, a trip or a birthday | |
| Script | Shows the output of your own commands as text or cards, and the progress of other programs | |

## Make it yours

Each component is worth customizing, not only choosing. Examples: two cities either side of the camera, which calendars count, how long a focus round is, which two readings System shows while closed. Colours and letters are chosen once for all of jpy, under Appearance. See Customization in DESIGN.md for the rules.

A setup keeps a whole arrangement under a name, so one Mac can look different for work, recording and travel. Setups can be shared as files, so what goes into one is a short list of allowed options, and anything personal stays out.

## Search and clipboard

Clipboard history is what many people keep a launcher for, so it is a first-class screen with its own shortcut (Shift Command V), not only a tile. It keeps 90 days on this Mac unless you choose otherwise, skips copies marked as private and ignored apps, finds text inside images, and pastes into the app in front.

Search (Option Space) opens apps and files, does sums, conversions and translations, pastes snippets and runs jpy's own commands. It also finds events for today and tomorrow and tasks due today, only from what this Mac may already read. It quits or restarts an app, puts the Mac to sleep and empties the clipboard, and asks once before it ends or deletes anything. When nothing matches, it offers to use what was typed. It covers what people pay clipboard, snippet, window and keep-awake apps for. Any result can have a keyword and a shortcut, and a folder of scripts takes the place of a store: no extension runs inside jpy, and none is offered to download. It is not a launcher platform.

What Search does not do, and why, is in [How Search compares](SEARCH_COMPARED.md).

## Working together

What one app cannot do alone. One quiet offer at the right moment, each with its own switch, and nothing is worked out anywhere but on this Mac.

- Mirror beside the camera before a call, only while Mirror is in jpy and the camera is free.
- Alerts wait for the end of a focus round. Calls do not.
- Search offers Calendar for a copied date and Maps for a copied address. It never comes first, so Return stays what it was, and it never opens anything by itself. It asks the clipboard history, not the clipboard, so macOS has nothing to ask.
- A setup comes with an external display or at set hours. Only the start and end of that moment switch, so a choice in between stays, and pages that are in no setup are never replaced.

Left out: files from the shelf in an event, because macOS has no public way to attach one, and a setup that changes with a call, because the notch would change just as people look at it.

## Google Calendar

macOS already syncs Google accounts both ways, including invitations and repeating events. jpy opens the right page of System Settings, then reads and writes through the system calendar. Signing in to Google directly would need Google's app verification, and an unverified app is limited to 100 users for the life of the project. It can be added later without changing the Calendar component.

## Behaviour people ask for

Requests on other notch apps shaped the defaults: a calm motion option, hiding in full screen, choosing the display, low battery use, a trackpad tap you can turn off, and a closed notch that grows for files but not for tabs and bookmarks.

## Next

In this order. Each one is here because people ask for it or leave over it, not because it would be nice.

1. **Trying the new permission of macOS 27.3.** Pasting, Windows and replacing the volume display need what used to be called Accessibility. macOS 27.3 calls it System & App Protection Override, and people can [allow it for chosen apps only](https://developer.apple.com/news/?id=oqng0zjk). jpy now uses the right name, asks about the app in front, and says "Copied, ⌘V pastes it" or names the app when it is refused. This follows the notes in Apple's 27.3 SDK, but nobody has run it on 27.3 yet. **Not proven:**
   - That a sent ⌘V reaches a chosen app and is dropped in the others. Apple does not write about it. [Another project measured it](https://github.com/TypeWhisper/typewhisper-mac/issues/2054) on beta 2.
   - What macOS answers about an app set to Ask First before you have said yes. jpy asks the app itself before it presses the keys, and takes anything unclear as a no.
   - Whether **Allow** brings up a question from macOS. jpy opens System Settings as well, in case it does not.
   - Whether the volume keys work with chosen apps only. jpy says they need all apps.
   - Whether the address jpy opens leads to the right list.

   The weekly check runs on macOS 27.0.1, where the choice does not exist, so it cannot answer any of these.
2. **A signed and notarized release.** macOS then opens jpy without refusing first, and an update keeps its permissions. Homebrew [asks for it too](https://brew.sh/2025/11/12/homebrew-5.0.0/). It needs a paid Apple developer account, which is not decided.
3. **Seeing which coding session waits for you.** Built, and waiting for a trial with real sessions. See below.

Not planned: hiding menu bar icons, because macOS 27 puts the ones that do not fit behind an arrow and broke several apps that hide more, and answering coding sessions from the notch, because a click could land on another command than the one you read.

## Later

Some things are finished or close to it, but wait on a branch of their own until they are tried on a real Mac. [PARKED.md](PARKED.md) says what could go wrong, how to try each one, and how to merge it:

- **Dragging a window from anywhere** while holding keys: `window-dragging`, with its open points in `docs/WINDOW_DRAGGING.md` there. That commit is already in this history and was taken out again, so bring it back by reverting 4f8eec4, not by merging.
- **Capture**, for text, codes and pictures from anywhere on screen: `parked/capture`.
- **Seeing which coding session waits for you**, with a click that goes to its terminal: `parked/agent-approvals`.

Slack and Gmail would need either an app that each of them reviews, or an access of your own that takes many steps to set up. Notifications have no public API. Music comes back as its own component.
