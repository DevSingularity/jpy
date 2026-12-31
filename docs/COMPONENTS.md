# Components

Everything you can put in jpy, what you can change about it, and what it needs. The pictures are drawn by the app itself, with sample data.

**Your day:** [Calendar](#calendar), [Weather](#weather), [Timer](#timer), [Tasks](#tasks), [Clocks](#clocks), [Notes](#notes), [Countdowns](#countdowns)<br>
**Work:** [Agents](#agents), [Teleprompter](#teleprompter), [Pull requests](#pull-requests), [Script](#script)<br>
**Your Mac:** [Shelf](#shelf), [Clipboard](#clipboard), [System](#system), [Mirror](#mirror), [Tools](#tools), [Windows](#windows), [Devices](#devices), [Capture](#capture)<br>
**Always there:** [Search](#search), [Alerts](#alerts)

## Where a component can be

- **On a page.** A page holds two components side by side, or one with more room. Agents always gets a page to itself. You can have up to eight pages.
- **In the header.** Up to four shortcuts beside the page tabs.
- **While closed.** Up to three. The first sits beside the camera, the second in a bubble, and the third is next in line. Anything happening now, such as a running timer, goes first. Timer, Tasks, Calendar, Weather, Clocks, Countdowns, Agents, Pull requests, System, Script, Tools and Devices have something to show there.
- **In full screen** the notch hides. It comes back for a call or a meeting, from a minute before the start to a minute after, and for up to a minute when a timer ended. A meeting without a call counts when it has a place or other people, so a block of your own time stays quiet. It shows only the time and **Join** or **Dismiss**, never a title. It stays away while the display is mirrored, while macOS reports that the screen is recorded or shared, and while another app keeps the display on, as films, slides and video calls do. The timer has to be one that shows while closed, or one you started from Search or a shortcut. Switch it off in Settings, **General**, "Except meetings and timers".
- **On a display without a camera** the closed notch can tuck away while it has nothing to show. A thin line stays at the top edge. Point at it and the notch opens. It is off to start with, in Settings, **General**, "Tuck away when empty".
- **In a window of its own.** Open it from Search, with its own shortcut, with the window button in the notch, or with a link such as `jpy://open/clocks`. Script has no link.

Settings, Appearance has three finished looks and the colours, letters and shape behind them. Each component can also have a colour of its own: one of the usual ones with a click, or any other. The last circle takes a value such as `#FF6B2C` or `rgb(255, 107, 44)`, a colour from the screen, or one from the colour window of macOS.

## Choosing one

Settings, **Library** shows every component, with sample data. A card has the closed notch above and half a page below it, says what you can do with it, what it needs, and where it is in use.

- **Find** one by what you call it: "pomodoro", "color picker", "stickies" or the name of a service such as Todoist. An option leads to its component too.
- **Try** opens it in its window, with your own data. Your pages stay as they are, and closing the window ends it, except for a running timer and keep awake. What you make while trying stays, such as a note. No component asks for a permission by being opened. If macOS asks later, the card says which button brings that up.
- **Click the picture** for a larger look: closed, half and whole page, what you can change, and the services it works with.
- **Make your own** is at the end, and comes up when nothing fits. It leads to the examples of [Script](#script).

Right-click a component to customize it, show it while closed, or remove it. One that is in none of these places does no work, except that a running timer and keep awake carry on when their window closes. Clipboard is the exception: it keeps collecting while one of its shortcuts is set.

While the display is off, the Mac is locked or a full screen app covers every display, nothing is read for the closed notch. A running timer still ends on time, and copies are still kept. In Low Power Mode, the closed notch asks less often: System every 15 seconds, Agents every 2 minutes and Pull requests every 15 minutes.

---

## Calendar

![Calendar](images/calendar.jpg)

Your week, the next event, and a button to join its call. The button also shows beside the camera, from a minute before the start until you join, for up to ten minutes. For the two minutes before that there is a button for Mirror instead, if Mirror is in jpy and no other app uses the camera. Type "Lunch 1pm tomorrow" to add an event.

Click the month to see all of it and jump to a day. When the last event of today is over, tomorrow shows below it. The list says where an event is when there is room for it. Click an event for its place, people and notes, with links you can open. **Do not announce** there is for a call you skip or a block of focus time. The closed notch goes on to the next event. Nothing changes in your calendar. The note button starts a note of your own with the name and date of the event, and opens the same one next time. When two events on one day have the same name, the time is in there too, so each has its own. You can also copy the link to the call. **Count down to this**, for an event on a later day, adds its date to [Countdowns](#countdowns). A right-click on an event does these things too. To move or cancel an event, open it in Calendar from there.

**An alert you cannot miss.** Off to start with. In Settings, Calendar, "Alert on every display", choose the start or 1, 2 or 5 minutes before it. A large card then lies over every display, with the title, the time, the place and who is in it. **Join** opens the call, **Snooze** brings the card back in a minute or at the start, and **Dismiss**, Escape or a click beside the card closes it. The app in front keeps the keyboard, so a Return meant for a mail closes nothing. Several events at one time share one card. It ends by itself three minutes after the start, and one that is more than a minute old after sleep does not appear. It comes for every event with a time, or only for those with a call or people. All-day, declined and hidden events, time shown as free, and events set to **Do not announce** never bring it, and working hours count for it too. A focus round does not hold it back. Calendar has to be in jpy for it, on a page, in the header or while closed.

The card stays away while macOS reports that the screen is recorded or shared, and while a display is mirrored. The closed notch then says it as usual. While another app keeps the display on, as calls, slides and films do, jpy cannot know who is looking. The card then says "An event" and names nothing. That check rests on a part of macOS Apple does not document, so without an answer from it the card names nothing either.

**Options:** the alert above and which events it is for, what the closed notch says (title, place, time) and how early (5 to 60 minutes before), the time left while an event runs with a short note five minutes before its end, more room when a call starts, the offer of Mirror, working hours only, how the day strip is laid out, how many days ahead to list, all-day and declined events, which browser calls open in, which calendars to show, and where new events go.

**Needs:** Calendar permission. jpy reads the calendars you have in macOS, so add a Google or other account in System Settings. Settings, Connections walks you through it for Google and notices when it worked. An invitation you have not answered has a hollow mark. Answer opens it in Calendar, because macOS does not let jpy answer for you.

## Weather

![Weather](images/weather.jpg)

The weather now and in the coming hours or days, for any city. It says whether to take a jacket or an umbrella in the next twelve hours, and from when: an umbrella from a 40% chance of rain, a jacket when it feels colder than 15° (59°F). Hours of the night do not count. While closed, an umbrella takes the place of the weather symbol when you need one, also for rain that starts in the next quarter hours. When rain is about to start or stop within two hours, it says so. Click the city to choose another of your places, and the two arrows to change between hours and days.

**Options:** how cold it has to feel for a jacket, your places, their order and your own names for them, hourly or daily, which details to show (rain, wind, UV index, humidity, air quality, sunrise and sunset), units for temperature, wind, rain and air quality, and whether the closed notch adds the chance of rain.

**Needs:** an internet connection. It starts with the city your time zone is named after. You pick the city, so it does not ask for your location. Data by [Open-Meteo.com](https://open-meteo.com/), and air quality by [CAMS](https://atmosphere.copernicus.eu/).

## Timer

![Timer](images/timer.jpg)

A timer that starts with one press on a length, or that you set by dragging a tape, a stopwatch, and focus rounds with breaks. The time left stays in the closed notch, and **+5 min** makes it longer, also right after it ended. A round says where you are before the long break, and a break can be skipped. Breaks start by themselves, and when one ends the notch offers the next round for a minute. A whole page also shows your focus this week and the total of last week, until a timer runs. jpy keeps only the time per day, for 90 days, on this Mac. Time while the Mac sleeps does not count, and a round that loses more than two minutes to sleep is not counted as one. A shorter sleep changes nothing. If a timer ended more than a minute before jpy could say so, because the Mac slept or jpy was not running, the notch shows when it ended and makes no sound. A timer that still runs goes on when jpy starts again, also one from a shortcut or Search while Timer has no place in the notch.

During a focus round, alerts from Agents, Pull requests and Countdowns and low device batteries wait. They come one after another when the round is over, the last three at most. Alerts wait in the same way, for up to eight hours, while the panel is open, while the Mac is locked and while every display is in full screen. Calls, and what you do yourself, still show at once.

**More than one timer.** Up to four run side by side, and one focus round beside them. Type "timer 10 pasta" in Search, or right-click a running timer and choose **Add a timer**. The others then stand under the large one, each with its name or its length. Click one to make it the large one, which is the one the buttons work on. The closed notch shows the one that ends next, with its name if it has one. Each rings at its own end, and says its name. "stop timer" offers each by name, and all of them at once. A timer that is over stays until you dismiss it or start another. All of them go on after a restart, and one timer alone looks as it always did. The name is saved with the timer and goes with it.

**A name for a round.** Press **Focus**, then **What are you working on?**, type a few words and press Return. A right-click on a task in Tasks offers **Focus on this**, and Search understands "focus 25 on the report". The name stands beside the time left, and the end of the round says it. The round after the break goes on with the same name until you dismiss or cancel the timer, or start another kind. A round needs no name, and without one nothing changes. jpy saves the name only with the running timer, so it is still there after a restart, and lets go of it once the round is over.

**Rounds in your calendar.** Off to start with. In Settings, Timer, switch on **Keep rounds in your calendar**, and each finished round becomes an event with its name, or "Focus" without one, marked as free. If you share that calendar, others see it. The event ends when the round ended and is as long as the focus was, so a pause is left out. Only what counts as a round is written, so not one you cancelled or one the Mac slept through. After a restart or a crash there is still only one event. If macOS or the calendar refuses, the round counts all the same, Timer says "Not in your calendar", and jpy does not try that one again.

macOS asks when you switch it on, and only for the right to add events. jpy then sees none of your calendars, and macOS uses your default one. To choose another calendar, macOS has to give jpy full access, which **Choose another** asks for. If jpy already shows your events, you can choose right away. A calendar you chose is never swapped for another: if it is gone, nothing is written. With the right to add only, jpy cannot look whether an event is there. If it quits in the second it writes one, it says "Maybe not in your calendar" instead of risking a second event.

**Options:** length of focus and breaks, a long break after several rounds, whether breaks start by themselves, whether alerts wait, whether rounds go into a calendar and into which one, up to four presets, the end sound, and time left, end time, or name and time left while closed.

**Needs:** nothing. Calendar permission only to keep rounds there.

## Tasks

![Tasks](images/tasks.jpg)

Today's tasks from Reminders, Todoist, TickTick and Linear in one list. Tick them off, or type "Call Sam tomorrow at 5pm" to add one.

Point at a task and click the calendar, or right-click it, to move it to another day of the coming week. It keeps its time, and you can undo it. Click **left today** to move everything from earlier days to today, or all that is left to tomorrow, in one go. Repeating tasks keep their own dates. A right-click also offers **Focus on this**, a focus round with the name of the task. Click the calendar beside **left today** for the next seven days and tasks without a date, and again for today. A task with a note shows small lines beside its date. Point at it for the button that opens the note.

**Options:** which lists to show, group by time or list, sort by due date or priority, overdue first, show what you finished today, where new tasks go and when they are due, and how many are left or what is next while closed.

**Needs:** Reminders permission, or a personal token for Todoist, TickTick or Linear. Tokens are kept in the Keychain. Real Todoist and Linear accounts have not been tried by hand yet.

**TickTick:** make the token on ticktick.com, under **Settings**, **Account**, **API Token**. TickTick hands out 200 tasks at a time, so with that many jpy says that there may be more. Tasks over several days show from their first day and keep their length when you move them. Nobody has tried this with a real account: it follows TickTick's own documentation, which does not say how it counts the last day of a task over several whole days. If the connection drops just while you add a task, trying again can add it twice. The Chinese service Dida365 is not included.

## Clocks

![Clocks](images/clocks.jpg)

A planner that lays working hours side by side, so you can find a time that suits both. **Suggest times** marks some on the next three days that work, without weekends and around your calendar if jpy may read it. All-day events do not count as busy. Copy the result as text or as a picture. There is a plain list of clocks too.

**Options:** cities with your own names and working hours, what sits left and right of the camera, 12 or 24 hours, AM and PM, and whether a whole page opens on the planner or the list.

**Needs:** nothing.

## Notes

![Notes](images/notes.jpg)

Notes and checklists. The checklist button turns lines into things to tick, and a list pasted into a checklist becomes items. End a line with `=`, such as "Tickets 3 * 48 + 12 =", to see the answer. Return or Tab keeps it. Each note is a plain text file. An event in Calendar can start one too.

**Your own folder:** in the settings of Notes you can choose another folder, such as an Obsidian vault or one in iCloud Drive. jpy then lists the 200 .md and .txt files in it that changed last, without those in folders inside. A new note is named after its first line when you leave it, and keeps that name. Choosing a folder never moves or deletes a file. jpy offers to copy the notes you have, and the originals stay. A note you delete there goes to the Trash.

**When something else changes a note:** jpy reads it again, while Notes is open and each time you open it. If you were writing in the same note, both texts stay: yours gets a file of its own beside the other, and the tile says "Both kept". What a folder cannot take, such as one on a drive you pulled out, waits in jpy until the folder is back. Line endings, tags and what Obsidian keeps at the top of a file stay as they are. A note still in the cloud loads when you open it. Links to other places are left out, and files over 500 KB or that are not text are only shown in Finder.

**Today's note:** the calendar button opens or starts it, and so does "today's note" in Search or a shortcut you choose. In a folder of your own it is called 2026-12-31.md. Obsidian can name its daily notes in other ways. Copy the format from there, with the folder in front if there is one: `Daily/YYYY-MM-DD`. The file is made with the first word you write.

**Search** finds words in your notes, those in the title first. It reads the 2,000 notes changed last, and only once you type.

**Options:** text size, count words or characters, check spelling, the folder, the name of today's note.

**Needs:** nothing. jpy sends the files nowhere, but a folder that syncs takes them along. A folder on a slow network drive can make the panel wait, so one on this Mac is better. A backup of jpy holds the notes in its own folder, not those in a folder you chose.

## Countdowns

![Countdowns](images/countdown.jpg)

The days until dates you look forward to, or since something began. Type "Lisbon 14 March", "Launch in 3 weeks" or "No sugar since 1 May". The notch reminds you at 9 in the morning the day before, and on the day. It can also show how much of the day, week, month and year has passed.

An event in Calendar can become one too: right-click on it, or open it, and choose **Count down to this**. It takes the date the event has at that moment and does not follow it, so when the event moves, change the date here as well. Of a series it takes that one day.

**Options:** a name, icon and colour for each date, repeat every year, say it the day before, count in days, weeks or weekdays, hours on the last day, the order, keep dates that are over, what the tile opens with, and what to show while closed.

**Needs:** nothing.

## Agents

![Agents](images/agents.jpg)

What is left of your Codex and Claude Code limits, when they reset (half a page mentions the week only when it runs low), and the tokens you used each day for two weeks. From half a limit on it says when that runs out at this pace, and once it is used up, how long until it is back. The folder button above the chart shows which projects used the tokens instead: since the five hours began, or today if that limit is not known. Those are the tokens used on this Mac, and the limit can also count other devices.

Recent lists the sessions of the last day and says which are still working. The menu beside each one copies the command that goes on with it in Terminal (once it is quiet), copies the path of its folder, or shows the folder in Finder.

**Follow sessions live** is off to start with. Turn it on in Settings, **Agents**, and add jpy's lines to Claude Code or Codex. Settings shows them to you first. Recent then says which session waits for you, and the closed notch names its project. A click goes to its terminal, and you answer there: jpy cannot allow or deny anything. Your sessions never wait for jpy, also when it is closed, hangs or is gone. A sound is there if you want one. **Remove from Claude Code** or **Remove from Codex** gives you the file back as it was.

Moved the folder of Codex or Claude Code, or more than one account? Add each folder in Settings, **Agents**, and give it a name. Each one then has its own tab, limits and tokens.

**Options:** which tools and which first, their folders, lead with limits, tokens or recent sessions, tokens by day or by project, a mark for an even pace, project names, when to turn orange, a warning when a limit may run out early or is back, a note when a session is done (off to start with), following sessions live, and what to show while closed.

**Needs:** Codex or Claude Code on this Mac. jpy reads their local logs and sends nothing. Claude Code gives its limits only to a status line, so for those you run one command in Terminal. It adds a small script to your Claude Code settings and keeps the status line you had. With several accounts there is one command for each. **Copy undo** gives you the command that takes it out.

## Teleprompter

![Teleprompter](images/prompter.jpg)

Your script right under the camera. It scrolls at a steady speed, moves while you speak, or follows your voice word by word. Keep several scripts, import text, Markdown, RTF or Word, put cues in [brackets], and fit the reading to a length of time. Start a line with # to name a part, then jump to it from the menu or read it again with one press. A PowerPoint file, which Keynote can export, becomes a script with one part for each slide that has notes. Every script remembers where you stopped. To record in takes, let it stop after each part: it waits at the next one, stays open and counts down again when you play. At the end you see how long you took, and when it follows your voice, which words you left out. On macOS 26 with Apple's on-device model available, it can also help you rewrite a script.

**Move while I speak** works in any language. The text moves at your words a minute while you talk and waits while you are silent. A short pause between words does not stop it, and it starts and stops softly. jpy only measures how loud the microphone is, understands no word and keeps nothing. It finds the level of the room by itself, so a fan or typing hardly ever moves the text, but somebody else talking near you does. It needs up to a second and a half to notice that you began, and about a second to notice that you stopped. Muting the microphone counts as silence.

**Options:** steady speed, moving while you speak or following your voice, words a minute, a count down before it starts, pause when you point at it, stop after each part, a clicker that moves the script instead of your slides, text size, column width, line spacing, highlight a word or a line, mirrored text, and hiding from screen sharing, which macOS may ignore.

**Needs:** nothing at a steady speed. Moving while you speak needs Microphone. Following your voice needs Microphone and Speech Recognition. macOS asks when you choose one of them, and what you say stays on this Mac. Neither has been tried by hand yet. If you share or record your screen, assume the script can be seen.

## Pull requests

![Pull requests](images/pulls.jpg)

How many reviews wait for you, and your own open pull requests beside them. Each one shows whether its checks pass, fail or still run, its approvals, requested changes and conflicts, and whether it is a draft. Click one to open it in your browser.

It asks GitHub once a minute while you look at it. While closed it asks every five minutes, and only if you turned that on. With **Say when checks finish** it asks once a minute while checks still run, and says once whether they passed or failed.

**Options:** which owners or repositories, hide drafts, hide bots (on to start with), the order, waiting reviews or your failing checks while closed, and a note when the checks on your own pull requests finish (off to start with).

**Needs:** a personal token for GitHub, kept in the Keychain. It is sent only to GitHub, with a search for your pull requests and the owners and repositories you named. A fine-grained token needs read access to Pull requests. It covers one owner, and GitHub does not let it read checks: they show a question mark, failing checks stay out of the closed notch, and no note comes when they finish. A classic token with the `repo` scope reads checks and covers every owner, but it could also change your repositories, so choose it only if you need that.

If you use GitHub's own command line tool, you need no token. Press **Use my GitHub CLI login** under Connections, which is there when jpy finds `gh`. This login reads checks, and like a classic token it could also change your repositories. jpy only reads. It keeps the login in memory, saves it nowhere, and asks `gh` for it again after each start and when GitHub no longer takes it. This works for github.com only, and needs version 2.103 of `gh` or newer.

Neither a real GitHub account nor the real `gh` has been tried by hand yet.

## Script

![Script](images/script.jpg)

What your own commands print. The first line is large and the rest goes below it. Start the first line with a number from 0 to 100 for a gauge, and write `label | value` on the others for rows. A [card](#cards) can show more, and [scripts for xbar and SwiftBar](#scripts-for-xbar-and-swiftbar) work too. Disk space, Git status and battery health are there as examples to start from. None of them uses the internet.

Half a page shows one command, with an arrow to the next. A whole page and the window show up to four side by side: the first four in Settings, and always the chosen one.

It runs only the commands you saved in Settings, and only while you can see them or while Script shows beside the camera. Closed, that is the chosen command, and of the first four those whose card could need you. A command stops after 10 seconds, together with everything it started, and jpy keeps up to 16 KB of what it prints. When jpy ends, also by a crash, its commands end with it.

**Options:** several commands with names and their order, how often to run, for all or for one, red when a command fails, the first line or the exit status while closed, what a click does (copy, open the first link, or run again), and the [progress of other programs](#progress-of-other-programs).

**Needs:** nothing. A command runs in zsh and may do whatever your account may do, so save only what you trust. It skips your shell profile. Tools from Homebrew, such as `gh`, work by name. Others you installed need their full path, such as `~/.cargo/bin/just`.

### Cards

Print one JSON object with `"card": 1` and nothing else, and Script draws it. This is a complete command:

```sh
cat <<CARD
{
  "card": 1,
  "title": "Shop",
  "symbol": "cart",
  "closed": "12",
  "value": "12 orders",
  "gauge": 0.6,
  "chart": [3, 5, 4, 8, 12],
  "rows": [
    {"label": "Waiting to be sent", "value": "2"},
    {"label": "Last order", "value": "$(date +%H:%M)", "link": "https://example.com/orders"}
  ],
  "attention": false,
  "link": "https://example.com"
}
CARD
```

Every field except `card` can be left out. Each is checked by itself, so a wrong one is only missing and the rest still shows.

| Field | What it is |
|---|---|
| `closed` | Short text beside the camera, up to 16 characters. Without it, the start of `value` |
| `symbol` | The name of an SF Symbol, such as `hammer.fill` |
| `title` | Takes the place of the name of the command |
| `value` | The one big fact |
| `gauge` | A number from 0 to 1, drawn as a bar, and as a ring while closed |
| `rows` | Up to 50, each with a `label` and, if you like, a `value` and a `link` |
| `chart` | 2 to 60 numbers, the newest last |
| `attention` | `true` when it needs you. It turns orange and comes first while closed |
| `link` | What a click on the title or the big fact opens |

Links have to start with `https://`. A card can hold no command. Anything that is not such an object, also when there is a warning around it, is shown as plain text. In zsh, `$(( 0.5 * 2 ))` prints `1.`, which is no number in JSON, so use `printf %.2f`.

### Scripts for xbar and SwiftBar

Save the path of the script as a command, and Script reads the common part of [their](https://github.com/matryer/xbar-plugins/blob/main/CONTRIBUTING.md#plugin-api) [format](https://github.com/swiftbar/SwiftBar#plugin-api):

```sh
echo "3 open | color=orange sfimage=tray.full"
echo "---"
echo "Fix the login | href=https://example.com/1"
echo "Update the guide | href=https://example.com/2 color=gray"
echo "---"
echo "Refresh | refresh=true"
```

The first line is the big fact. More titles above the first `---` come first in the rows, and each later `---` is a thin line. Submenus are shown flat, a little further in. A row may still have a value, as in `main | 4 min | color=green`.

| Parameter | What it does |
|---|---|
| `href` | A click opens it, `http` and `https` only. On the title, a click on the title |
| `refresh=true` | A click runs the saved command again |
| `color` | A name or `#RGB`, `#RRGGBB`. Of two, the second. Dark ones are lightened until they can be read. With one colour for all of jpy, it is not used |
| `sfimage` | An SF Symbol |
| `length` | Cuts the row there. Pointing at it shows all of it |
| `trim=false` | Keeps spaces at the start |
| `disabled=true` | A click does nothing |
| `dropdown=false`, `alternate=true` | The row is left out, unless it is the title |

All others, such as `size`, `font` and pictures, are left out and never shown as text.

**Output never decides what is run.** A row with `bash`, `shell` or `terminal` stays plain text with a small terminal sign, also when it has a link. A script can print what it got from the internet, so a click must not run it. Save such a command in Settings, where you can see it.

Output counts as this format when a line after the first is only `---`, or when a line has nothing but parameters after a `|` and at least one that nobody prints by chance: `href` with an address, `color`, `refresh`, `sfimage`, `bash`, `terminal` and the like. `Free | 149 GB` and `Shoes | size=42` stay a label and its value. In this format only a percentage at the start makes a gauge, because many titles are a count.

jpy runs these scripts as often as Settings says, not as their file name does, and keeps 16 KB of what they print. A script with large pictures in it may lose its last rows.

### Progress of other programs

Switch on **Show progress of other programs** in the settings of Script, and any program can say how far it is. It saves a small file such as `build.json` in `~/Library/Application Support/jpy/live`: a card with these fields as well.

| Field | What it is |
|---|---|
| `progress` | A number from 0 to 1 |
| `done` | `true` when it is finished |
| `failed` | `true` when it went wrong |
| `ends` | When jpy should stop showing it, whatever happens: seconds since 1970, or `"2027-01-31T18:00:00Z"`. Without it, an hour after the last save, and never more than a day |

```sh
live="$HOME/Library/Application Support/jpy/live"
echo '{"card": 1, "title": "Build", "progress": 0.64}' > "$live/build.json"
echo '{"card": 1, "title": "Build", "done": true}' > "$live/build.json"
```

The closed notch says "Build 64%", then shows a tick or a cross for a moment. Open, everything under way is listed with the time that passed. What is over stays in the list for 10 minutes, and then jpy deletes its file. The closed part needs Script to be on **While closed**.

For Terminal, Settings has a short zsh function to copy into `~/.zshrc`. After that, `jpylive make` shows when make started, and how it ended. It passes on the name of the command, its folder and its exit status, not what you typed after the name.

macOS tells jpy when the folder changes, so nothing is asked again and again. jpy reads the 20 newest files of up to 16 KB each, follows no links to other places, and runs nothing it finds there. Switched off, the folder is gone, and programs can see from that that nobody is looking.

## Shelf

![Shelf](images/shelf.jpg)

Drop files, links or text on the notch and drag them out later. Until then files stay where they are.

**Dragging out** works as in Finder. On the same disk the file moves, on another one it is copied. Hold ⌥ to copy, or ⌘ to move. The shelf follows a file that moved, or lets go of it if you do not keep items. One that went to another disk or to the Trash leaves the shelf. Turn on "Always copy" if the original should never move. An app that takes a file as an attachment only reads it, and jpy itself never deletes an original.

Copies jpy had to make itself, such as a photo dragged out of Photos, may be the only ones. They are always copied, and so is everything you drag together with one. If you do not keep items, such a copy stays on the shelf until it has arrived in a folder, even if other things leave. It is deleted only after you remove it or it has arrived.

**Downloads:** turn on "Show downloads" and the closed notch shows a ring with the percentage while something downloads, then a tick for a moment. On the shelf you see each one coming, with a button to cancel it where the browser allows that. The last four finished files wait there, ready to drag out. A download that breaks off leaves nothing behind. Removing one from the shelf leaves the file in Downloads. jpy never searches the folder: it reads the progress browsers give to macOS, so a program that gives none stays unseen, and so does a download into another folder.

Far from the notch? Shake the file while you drag it and the shelf opens beside the pointer. It leaves again if you drop nothing.

Drag the title to take everything along at once, or only what you selected. Paste puts what you copied on the shelf, also a screenshot taken to the clipboard. Right-click a picture and choose New picture for a JPEG, a PNG or a smaller one. Zips, new pictures and pasted ones are saved in a folder named jpy in Pictures, and stay there until you delete them. A document with several pages gives one picture for each page, and animations are left alone. Undo goes back one removal at a time until the shelf closes.

**Make smaller:** right-click a video, a PDF or a sound. The original is only read. The new file is a card of its own, saved in the same folder in Pictures with "small" after its name, and the size before and after stands beside it until you close the shelf.

| | For a message | To keep |
|---|---|---|
| Video | 720p, about 15 MB a minute, plays everywhere | 1080p, about 38 MB a minute, HEVC |
| Sound | One channel, half a megabyte a minute, fine for a voice | Two channels, 1 MB a minute |
| PDF | Pictures at 144 pixels per inch, sharp on a screen | Pictures keep every pixel. Only a PDF whose pictures were never compressed gets smaller |

If it would save less than a tenth, jpy says so and keeps nothing. Several files go one after another, and the cross on a card stops that one. Where a video was filmed is left out.

A PDF keeps its text, links and pages. macOS can turn letters into others that only look the same, most often in Chinese, Japanese, Hindi and Thai, so jpy compares every page and leaves such a PDF as it is. The same goes for one that is signed, has files attached or hides a layer. Page labels such as "iv" are lost.

While it works, the closed notch shows a ring with the percentage, then a tick with the new size. For a PDF it says "Working", because macOS does not tell how far it is. If something downloads at the same time, this comes first, because you just asked for it, and the ring of the download is back right after. The open shelf shows both.

A second jpy does the work with a low priority, so a damaged file cannot stop the notch, and it is ended after ten minutes without any progress. In Low Power Mode it does not wait: macOS slows the Mac down, and jpy leaves the fast cores alone. If you quit, that file is given up and nothing half done stays. It goes on when you close the shelf, and also when you change to a setup without the shelf.

**Options:** clear after a day, a week, a month or never, keep things after you drag them out, always copy, show downloads, open while you drag a file (never, when shaken or always), and extra places to drop on: AirDrop, Copy path and Zip.

**Needs:** nothing. For downloads, access to the Downloads folder. macOS asks once you turn them on. The progress has been tried with a small program that publishes it like a browser, not yet by hand with each browser. Making files smaller has been tested with made up files, not yet through sleep.

## Clipboard

![Clipboard history](images/clipboard.jpg)

What you copied: text, links, images, files and colours. Press ⇧⌘V to search it from any app. It also finds the text inside images.

Press ⌘K on a copy for everything you can do with it: paste it or only copy it, edit it first, give it a name, pin it, or save it as a snippet for Search. It also reads the text and QR codes in images. At the end of the same list you can delete the last 5 minutes, 15 minutes or hour, or all of today. Pinned copies stay.

**Options:** keep a history or not, recent or pinned on the tile, row size, pinned groups, whether Return pastes into the app you are in or only copies (⌘Return does the other), paste without styling, move used copies to the top, how long and how many to keep (three months and no limit to start with), apps to ignore, and a sound. Settings, Shortcuts has "Paste one after another", which has no keys until you record them. It starts with your newest copy, and each press pastes the one before it. The names of the pasted and the next copy show beside the camera. Without Accessibility each press puts the next copy ready, and you paste it with ⌘V.

**In another form:** ⌘J lists the other ways to paste a copy, with a preview of each. Text can go on one line, as a list, in capitals, small letters or title case, and JSON laid out or on one line. A link can go without its tracking, as a Markdown link or as only the site. A colour can go as Hex, RGB, HSL or SwiftUI, and a file as its name, its path or a path for Terminal. The last form is a translation into the language chosen in Settings, Search, from macOS 15. The preview shows the start of a long text, and Return pastes all of it. The copy itself stays as it was.

**In other words:** on macOS 26 with Apple Intelligence turned on, ⌘J also offers a copy with its spelling and grammar fixed, shorter, friendlier or more formal. Stay on one of them and Apple's model writes it on this Mac. You read it first, Return pastes it, and Escape stops it. The copy in your history stays as it was. The model reads about two pages, does not know every language, and can get things wrong. Without Apple Intelligence none of this shows, and Settings, Clipboard says why.

**A table out of an image:** from macOS 26, ⌘J on an image with a few pieces of text in it also offers **Table**. Stay on that row and jpy looks for rows and columns and shows them, usually within a second. Return pastes them as cells in a spreadsheet and as a table in a document. A formula gets a ' in front, so that nothing from a picture runs by itself, and the preview says so. Look over the numbers before you use them: small or blurred ones can be read wrong. jpy looks only when you ask, and only on this Mac.

**Search:** a word with a typing mistake still finds its copy. Those come under "Close to what you typed", and only when nothing matches exactly.

**Several at once:** ⇧↓ in the history chooses more copies, and so does a click with ⌘ or ⇧. ⌘D chooses copies that are apart: press it on each one, and move or search in between. Return pastes them in the order you copied them, one per line as plain text. ⌘J joins them with commas, spaces or empty lines, or as a list, instead. Images and files go as files when no text is among them. ⌘⌫ deletes them all, and ⌘Z brings them back. ⌘S puts an image in the jpy folder in Pictures.

**Accessibility:** Return needs it to paste. Without it, Return copies and says so beside the camera. The history offers once to turn it on, and pasting works as soon as you allow it.

**Passwords:** what you copy in Passwords is never kept, neither in the app nor in its window in the menu bar, as long as Passwords is among the ignored apps.

**If the history is lost:** without its file, jpy starts a new history and moves the pictures of the old one to a folder named kept-pictures beside it. Settings, Clipboard says so and shows the folder. **Clear everything** deletes them too.

**Limits:** a text can be up to 50 MB and a picture up to 250 MB. Text and pictures copied on your other devices are kept too, but not files, because looking at one would fetch all of it.

**Needs:** Accessibility to paste for you. Without it, jpy copies and you paste. If you allowed only some apps, which macOS 27.3 offers, jpy copies in the others. A newer macOS may also ask whether jpy can paste from other apps. The history is not encrypted. It stays on this Mac, in a folder only your account can open. What password managers mark as private is skipped.

## System

![System](images/system.jpg)

What uses your CPU, memory, energy, disk and network, with the top apps for each and a graph of the last 24 seconds. A whole page also splits memory into app, wired and compressed. Energy per app is an estimate.

The network page has a **Speed test**, and so has Search: "speed test". It says how fast you download and upload, how long a file of 1 GB takes, and whether calls stay smooth while something loads. It takes up to a minute and you can stop it. Close the notch meanwhile and the result shows beside the camera. The last result stays with its time.

It reads your Mac only while you look at it. While closed, it reads just the one or two values shown there.

**Options:** which readings and in what order, which one it opens to, a new reading every 2, 4 or 6 seconds, bytes or bits for the network, how many top apps, what sits left and right of the camera, and a level for each reading above which it takes a warning colour.

**Needs:** nothing. The speed test uses data and asks a server of Apple, with the tool that macOS brings along, and only when you start it. Top apps are your own, not the parts of macOS that run by themselves. A Mac without a battery shows no power draw.

## Mirror

![Mirror before the camera is started](images/mirror.jpg)

A quick look at yourself before a call. The first time, press Start and macOS asks for the camera. After that, opening Mirror from the header or Search starts it, in the notch or in its own window, and leaving stops it. On a page it always waits until you press Start. Take a photo if you like what you see.

**Options:** which camera, the shape of the picture (the whole picture as a call shows it, a filled tile, or a circle), flipped or not, zoom, a light around the picture, and photos to the shelf or the clipboard.

**Needs:** Camera permission. It has not been tried by hand with a real camera yet, so the picture above shows it switched off.

## Tools

![Tools](images/tools.jpg)

Small switches: keep the Mac awake, also while an app runs or while plugged in, pick a colour from the screen, mute the microphone or choose another one, switch the sound output, eject disks, remove the formatting from copied text, switch dark mode, hide the desktop icons before you share your screen, and lock the keyboard while you wipe it. The first three are there to start with. A whole page fits six, half a page three. Search knows "dark mode" and "hide desktop" too, and both can have a shortcut. Hidden icons stay hidden when jpy quits. To get them back without jpy, turn on the items on the desktop in System Settings, **Desktop & Dock**.

**Apple Shortcuts:** in Settings, Tools, **Add a shortcut** makes a button for one of yours. Run starts it in the background, and the same button stops it. A note beside the camera says when it is done, what it answered if that is one short line, or that it could not finish. The button keeps working when you rename the shortcut. If you delete it, the button says so and offers Remove. jpy hands a shortcut nothing, neither what you copied nor what you selected, and sets no time limit. One that still runs when jpy quits goes on by itself. Buttons for shortcuts stay out of shared setups.

The Mac also stays awake until a time of day: choose it under the dots beside the durations, or type "awake until 6pm" in Search.

**Lock the keyboard** holds back every key for 30 seconds, 1 minute or 2 minutes, also with "lock keyboard" in Search. The mouse stays free, and the notch shows the time left and **Unlock**. It always ends: by its timer, which nothing can turn off, by a click on Unlock, when the Mac locks or sleeps, and when jpy quits or crashes. While a password field has the keyboard, macOS hides its keys from jpy, so the lock does not start then.

**Options:** which tools and shortcuts and in what order, how long to stay awake, keep the display on, stop when the battery is low, pause while the Mac is locked, and how colours are copied (HEX, RGB, HSL or SwiftUI).

**Needs:** nothing, except that locking the keyboard needs Accessibility.

## Windows

![Windows](images/windows.jpg)

Snap the front window to a half, a quarter, a third, the centre or the whole screen, or send it to the next display. Restore puts it back. Side by side takes two: the front window goes left and the one behind it right, and a second click swaps them. Each window has its own Restore.

**Scenes** keep where all your open windows are, under a name such as Work, and bring them back later. Press the scenes button on the tile, then **Save windows**, or type "save windows" in Search. "Bring back work" does the rest, and like any result of Search it can have a shortcut of its own. jpy says how many windows it placed, such as "7 of 9 windows placed". It only moves what is open: nothing is opened, closed, hidden or brought to the front. Windows that are not there, minimized, in full screen or on another desktop are left out. **Undo** puts them back where they were before, once.

With the same displays, every window goes exactly where it stood. When a display is missing or another one is there, its windows go to one that is connected, in the same half or the same relative place, and always fully in sight.

A scene can also come back by itself when its display connects. That is off until you choose it, under the three dots of a scene in Settings, Windows. It works while Windows is on a page or in the header. jpy waits until the displays have not changed for two seconds and nobody has typed or dragged for two more, then does it once. If the Mac is locked, it waits until you unlock it. If you keep typing for two minutes, it leaves your windows alone. A display that was connected when jpy started, or was away for less than 15 seconds, does not count as connecting.

jpy keeps up to 12 scenes: the app, place and size of each window, and the names and sizes of your displays. It never keeps the title of a window. To tell two windows of one app apart it keeps a number made from the title, one of 65,536, from which nobody can read the title. If titles changed since, the order of the windows decides. Scenes stay on this Mac, and setups and backups leave them out.

**Options:** which layouts to show and in what order, the gap around windows, a shortcut for each layout, whether pressing it again changes the size, and your scenes, with the display that brings one back.

**Needs:** Accessibility. If you allowed only some apps, which macOS 27.3 offers, the tile says when the app in front is not one of them.

## Devices

![Devices](images/devices.jpg)

The battery of your Bluetooth headphones, mouse, keyboard and more, with the lowest one large. Headphones and speakers that are away show **Connect**, and "connect headphones" or "connect" and a name does the same in Search. When it does not work, it says what to check. There is no Disconnect, because macOS often connects them again by itself. After a while it also says about how many hours of use are left. Not every device reports its battery. A low battery warns once, with the hours left when they are known, and a last time at half that level. A warning you could not see, because the Mac was locked or an app filled the display, comes later.

While the battery of this Mac charges, it has a row too, with the watts of the charger and about when it is full. macOS needs a minute or more after plugging in to work out the time, and does not always tell it. When it holds the battery at a limit, such as 80%, nothing charges and the row is gone.

**Options:** the row for this Mac, which devices, their order and names, a warning for a low battery (below 20% to start with), a note when headphones connect (also without Devices in the notch, then without name and battery), which device to show while closed, and whether it shows only when it is low.

**Needs:** nothing to show batteries, it reads what macOS already knows. Bluetooth for Connect: macOS asks the first time you press it, never before. If you say no, macOS may hide the batteries from jpy as well. If Bluetooth access for jpy is off in System Settings, the tile says so.

## Capture

![Capture](images/capture.jpg)

Grab text out of a picture, a video or a slide, read a QR or bar code, or take a picture of an area, a window or the screen. You select with the selection macOS uses for its own screenshots. Text goes to the clipboard, and the notch shows the first words. A code is only shown: you copy it or open its link with a click. jpy leaves the notch and the Capture window out of its pictures. Escape ends a selection, and so does asking for another one. One that nobody finishes ends after two minutes, or when the Mac locks.

The last pictures stay on the tile. Click one to copy it, drag it out, or right-click it to grab its text or delete it. If you keep fewer, jpy asks and then deletes the older ones. If the folder you chose is gone, the picture lands on your clipboard. The picture made to read text or a code is deleted at once.

Kept pictures are in jpy's own folder, not encrypted. Only your account can open them, and Time Machine and jpy's backups leave them out. Grabbed text is a copy like any other, so the clipboard history keeps it.

When grabbed text stands in columns, **Copy as table** copies it with its rows and columns, for a spreadsheet or a document. This needs macOS 26. For that jpy keeps the picture in memory until you close the text.

**Options:** what is on the tile, join lines that were only broken to fit, where pictures go (clipboard, shelf or a folder), PNG or JPEG, wait 3, 5 or 10 seconds first, include the pointer, how many pictures to keep, the camera sound, and a shortcut for each.

**Needs:** Screen Recording, which newer versions of macOS call Screen & System Audio Recording. macOS asks the first time you capture, and jpy has to be opened again afterwards. After an update macOS can forget it while its list still shows jpy as allowed: remove jpy from the list, then add it again. Without it, press ⌃⇧⌘4, select, and **Read it** in Capture reads the text from the clipboard. Now and then macOS may ask again whether jpy may still see the screen. All reading happens on this Mac.

---

## Search

![Search](images/search.jpg)

Press ⌥Space in any app. If another app already has it, Welcome and Settings, Shortcuts offer free ones. Open apps, find files by name in your home folder, work out sums, units, currencies, times and dates, and use your own snippets and web links. It runs commands too: "timer 10" starts a timer, "focus 25 on the report" starts a focus round with a name, "task call Sam" adds a task and "note buy milk" adds a note. "define" and a word looks it up in the dictionary of macOS, and "20% off 80" works out the price. "volume 40" sets the volume, "sound output" lists where sound can go, "eject" ejects all disks, and "event lunch 1pm tomorrow" adds an event. Words in a note find that note, and words in a copied image find that image. On a file, ⌘Y is Quick Look and ⌥⌘C copies its path. Type : and a word for emoji and symbols, such as :heart. "join call", "mute", "play script", "dark mode" and "focus" act at once. It also finds events for today and tomorrow and tasks due today. "quit mail" and "restart mail" work on open apps, and "sleep" puts the Mac to sleep. Quitting an app or emptying the clipboard asks for a second Return first. A file that can run something is shown in Finder instead of opened.

**Translations:** "translate good morning to german" and "good morning in german" show the translation, and Return copies it. "translate" and only the words goes into the language chosen in Settings, Search, Translations. Until you choose, that is the other language of this Mac, or English. Names of languages work in English and in the language of your Mac. macOS translates on this Mac. If a language is missing, Search says so, and Return opens Settings, where macOS asks before it downloads the language from Apple. This needs macOS 15. Before that, nothing about it shows.

**Currencies:** "20 usd in eur" or "€20 in rupees". The rates are the ones the European Central Bank publishes each working day. jpy loads the whole table when you ask for a currency, keeps it for the day, and never sends what you typed. Without the internet it goes on with the last table. The day of the rates always shows. They are for information, and a bank will charge its own.

**Ports, passwords and codes:** "port 3000" shows which of your programs uses that port, and ends it after a second Return. What belongs to macOS is only named. "password 20" makes a password with 20 characters, between 8 and 128. It is marked as private when you copy it, so clipboard histories that respect that leave it out, as jpy does. "qr" and a link or a text shows a code, and Return copies it as a picture.

**Actions:** ⌘K on any result lists what you can do with it. There you can also give it a keyword of your own, or a shortcut that works in every app. Settings, Search lists them all.

**Blanks:** a link or a snippet can have blanks, and Search asks for them one after the other. Write `{argument name="owner"}`, with `default="..."` for a usual answer or `options="low, high"` for a choice. A snippet can also hold `{date}`, `{time}`, `{clipboard}` and `{cursor}`, where the caret ends up. Dates can shift and have a format: `{date offset="+2d" format="yyyy-MM-dd"}`. A link can open a folder or a file, and in an app you name. One that sends what you copied shows the whole address before Return. If jpy quits while a snippet or a link is open in Settings, what you typed is kept as a draft, and the sheet offers it the next time.

**Typing mistakes:** when nothing matches, Search looks for what you probably meant, so "calender" finds Calendar. Words of up to four letters only allow two swapped letters. Return waits for a second press when you were too quick to see the guess, and a guess that would run a script or change something on your Mac always asks.

**Scripts:** add a folder in Settings, Search, Scripts, and Search lists the scripts in it that start with the header Raycast uses. It understands the title, the three modes, emoji icons, a description, up to three arguments, a confirmation and the folder to run in. A script needs a first line such as `#!/bin/bash`, or a name that ends in .sh. It runs only when you choose it, and it can do whatever you can do on this Mac, so add only folders you trust. Other programs can see a password you give a script as an argument while it runs. Icons that are pictures are not shown, and a script that refreshes by itself runs only when you ask. While one runs you can go on: how it ended appears beside the camera with its name. Escape stops the one you are looking at, ten minutes stop any, and so does quitting jpy. To see a result all the time, use the Script component.

**Apple Shortcuts:** type the name of one, and Return runs it in the background. How it went appears beside the camera. While it runs, Return on the same row stops it. It gets no input from jpy. Search asks macOS for their names when you type, once for each time you open it, and never while closed. To leave them out, turn off Apple Shortcuts under the kinds of results.

Copy "Dinner with Ana Friday 7pm" or an address, open Search within five minutes, and a row offers Calendar or Maps. ⌘1 takes it. Calendar opens with the event filled in and saves nothing until you press Return. The row uses your clipboard history, so without a history there is none.

**Options:** your links and snippets, an import for both from Raycast, keywords and shortcuts, folders with scripts, which kinds of results to show and in what order, the language to translate into, and whether recent things and what fits a copy appear before you type. Every shortcut in jpy is on one page, Settings, Shortcuts.

**Needs:** nothing for most of it. A web link opens in your browser. Translations need macOS 15 and a language downloaded once, and currencies need the internet once a day. What it learns about your habits stays on this Mac.

**Coming from Raycast:** run Export Snippets or Export Quicklinks there, then choose the file in Settings, Search, Snippets. jpy shows how many it found before it adds any, skips the ones you already have, and opens nothing. Links to files and links with several blanks come along too. The `.rayconfig` file is locked and cannot be read. [How Search compares](SEARCH_COMPARED.md) says what you gain and what you lose.

## Alerts

![The volume shown in the notch](images/alert.jpg)

Charging, volume and brightness, shown in the notch. Plugging in also says how many watts the charger gives, and when the battery is full if macOS already knows. Volume and brightness are off until you turn on **Show volume and brightness in the notch**, first in Settings, Alerts. It replaces the display of macOS and asks for the permission that takes. In full screen and while jpy is open the keys still get the display of macOS, because the closed notch is not there to show it. Agents, Devices and Countdowns show their warnings there too, each with its own option.

**Options:** volume and brightness in the notch, both or one of them, and whether they replace the ones macOS shows. Power connected or disconnected, low battery and at what level, and keyboard light, each on or off. A bar or only the number, and how long they stay. Headphones connecting is an option of [Devices](#devices).

**Needs:** nothing to show them. Replacing the macOS display needs Accessibility, on macOS 27.3 for all apps.
