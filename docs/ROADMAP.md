# Library and connections

jpy is a set of components you choose from, not a fixed set of tabs. A component does one job. A connection brings in data from a service, and a component can use several.

## Rules

- The notch is for what stays in sight, a window for what you need now. Nobody needs every component in the notch, so each one also opens on its own from Search, a shortcut or a link such as `jpy://open/clocks`.
- A component that is not on a page, in the header, in the closed notch or in an open window does no work at all.
- No jpy server and no shared app secrets. A connection either goes through macOS or uses a token you create, kept in the Keychain.
- Each component works or explains itself without a connection.
- Everything is built in. Third-party code is not loaded. The Script component is the way to extend jpy.

## Components

| Component | Why it earns a place | Uses |
|---|---|---|
| Calendar | Next event, join the call, quick add | macOS Calendar, Google through macOS, calendar links |
| Weather, Timer, Shelf, Agents, System, Mirror | First release | |
| Tasks | Today's list, tick things off | Reminders, Todoist, Linear |
| Pull requests | What waits for you, and whether checks pass | GitHub |
| Clipboard | Recent copies, on this Mac only | |
| Notes | One scratchpad that is always there | |
| Clocks | Other time zones, with a slider to plan a call | |
| Tools | Keep awake, pick a colour, mute the microphone | |
| Teleprompter | Text right under the camera, so your eyes stay on it | |
| Windows | Snap windows, the reason people buy window managers | Accessibility |
| Devices | Headphones, mouse and keyboard battery before they run out | Bluetooth |
| Countdowns | Days until a launch, a trip or a birthday | |
| Script | Shows the output of your own command | |

## Make it yours

Each component is worth customizing, not only choosing. Examples: two cities either side of the camera, the reading System shows while closed, which calendars count, what a focus session looks like. See Customization in DESIGN.md for the rules.

## Search and clipboard

Clipboard history is what many people keep a launcher for, so it is a first-class screen with its own shortcut (Shift Command V), not only a tile. It keeps 90 days on this Mac, skips passwords and ignored apps, finds text inside images, and pastes into the app in front.

Search (Option Space) opens apps, does sums and conversions, expands snippets and runs jpy's own commands. It also finds events for today and tomorrow and tasks due today, only from what this Mac may already read. When nothing matches, it offers to use what was typed. It covers what people pay clipboard, snippet, window and keep-awake apps for. It is not a launcher platform.

## Google Calendar

macOS already syncs Google accounts both ways, including invitations and repeating events. jpy opens the right settings pane, then reads and writes through the system calendar. Signing in to Google directly would need Google's app verification, and an unverified app is limited to 100 users for the life of the project. It can be added later without changing the Calendar component.

## Behaviour people ask for

Requests on other notch apps shaped the defaults: a calm motion option, hiding in fullscreen, choosing the display, and low battery use.

## Later

Holding keys to drag a window from anywhere is parked on the `window-dragging` branch, with its open points in `docs/WINDOW_DRAGGING.md` there. That commit is already in this history and was taken out again, so bring it back by reverting 4f8eec4, not by merging.

Capture (text, codes and pictures from anywhere on screen) waits on the `parked/capture` branch until it is tried on a real screen. Merge that branch to bring all of it back.

Slack and Gmail need reviewed apps. Notifications have no public API. Music comes back as its own component.
