# Parked work

Four things are built but not in jpy. Each waits on a branch of its own, because it can only be proven on a real Mac, or because it carries a risk that needs a decision first.

| Branch | What it does | Why it waits | Risk of trying it |
|---|---|---|---|
| [`parked/capture`](#capture) | Grabs text, codes and pictures from the screen | Nobody has tried it on a real screen | Low |
| [`parked/agent-approvals`](#coding-sessions-that-wait-for-you) | Shows which coding session waits for you | Nobody has tried it with a real session | Low, with a copy of two files |
| [`parked/move-without-asking-again`](#moving-without-the-second-question) | Spares people a second macOS warning after installing | It skips a security question of macOS | Low to try, but a decision to ship |
| [`window-dragging`](#dragging-windows) | Moves a window by holding keys | It can block your clicks, and the fixes are barely tested | High |

Try them in that order. The first two are the closest to ready.

## Before you try any of them

A trial build uses the same settings, notes and permissions as your normal jpy. The branches are also older than what you have, and an old jpy drops settings it does not know. So keep a copy first. In Terminal:

1. Quit jpy from its menu bar icon.
2. Copy what it keeps:
   ```sh
   mkdir ~/Desktop/jpy-before
   cp -R ~/Library/Application\ Support/jpy ~/Desktop/jpy-before/data
   defaults export dev.devsingularity.jpy ~/Desktop/jpy-before/settings.plist
   ```
   The copy holds your notes and clipboard history, so delete it when you are done.
3. Go to the jpy project and get a second folder for the trial, with the name of the branch at the end:
   ```sh
   git fetch
   git worktree add --detach ../jpy-try origin/parked/capture
   cd ../jpy-try
   scripts/package.sh
   open dist/jpy.app
   ```

macOS treats every build as a new app. It can ask for permissions again, or list jpy as allowed although it is not. If so, remove jpy from that list with the minus button and add it again.

**To go back**, quit the trial jpy and run:

```sh
mv ~/Library/Application\ Support/jpy ~/Desktop/jpy-trial-data
cp -R ~/Desktop/jpy-before/data ~/Library/Application\ Support/jpy
defaults import dev.devsingularity.jpy ~/Desktop/jpy-before/settings.plist
git worktree remove --force ../jpy-try
```

Run the last line from the jpy project. Then open your normal jpy.

---

## Capture

Branch `parked/capture`. It has everything `build/v1` had on 30 December 2026.

**What it does.** Select part of the screen and its text lands on your clipboard, also from a video or a slide. It reads QR and bar codes, and takes pictures of an area, a window or the screen. The last ten pictures stay on the tile to copy or drag out. It uses the macOS screenshot tool to select, and reads everything on this Mac.

**Why it waits.** The tests use drawn pictures and a stand-in for the screenshot tool. The real selection, the permission and several displays have never been tried.

**What could go wrong**

- jpy could show up in its own picture, or stay hidden afterwards. It hides while you select and comes back when you are done. If the notch stays away, quit jpy and open it again.
- macOS could keep refusing although jpy is allowed, most likely after an update.
- A picture can hold something private. The last ten are kept unencrypted in `~/Library/Application Support/jpy/captures`. Pictures made to read text or a code are deleted at once.
- Grabbed text goes to the clipboard, so the clipboard history keeps it too.

**How to try it**

1. Follow [Before you try](#before-you-try-any-of-them) with `parked/capture`.
2. Press ⌥Space, type "capture" and press Return. Capture opens in a window.
3. Click **Grab text**. macOS asks for Screen Recording. Allow it in System Settings, then quit jpy and open `dist/jpy.app` again.
4. Open Capture again, click **Grab text** and select some words in a picture. The window should vanish while you select and return with the words. Paste them somewhere.
5. Press Escape during a selection. Nothing should change, and your clipboard should be as it was.
6. Try a QR code. Its link should show, and open only when you click it.
7. Take an area, a window and the screen. Look for jpy in each picture. It should not be there.
8. Click the small timer until it says 3s, then take an area. The notch should count down. Take another and press the button again while it counts. It should stop.
9. Add Capture to a page in Settings, set a shortcut for **Grab text**, and use it from another app and from a full screen app.
10. With a second display, take the screen while the pointer is on each one. You should get the display with the pointer.

**How to merge it.** An ordinary merge. The branch already undoes the commit that took Capture out.

```sh
git switch build/v1
git merge origin/parked/capture
scripts/test.sh
```

Six files conflict today:

- `QuickItem.swift`: both sides add to the same lists, so keep both. In `primaryTitle`, keep the shorter side from `build/v1`, and give `verb` a case for Capture: `case .capture: "Capture"`.
- `NotchController.swift`: keep the lines from `build/v1` that hide the notch from recordings, without `trackPrivacy()` and `sharingType`. Add `pictureWatch` and the check for `.selecting` from the branch.
- `PreferenceFields.swift`: keep the line from `build/v1` and add `captureOptions.shortcuts`.
- `README.md`, `ROADMAP.md` and `screenshots.sh`: keep `build/v1`, and add what the branch says about Capture. Script is finished now.

It brings its own section for `COMPONENTS.md` and its lines for the README. Run `scripts/screenshots.sh` for the pictures in the docs. The welcome does not mention Capture yet, on purpose: asking for Screen Recording in the first minute puts people off. Add it to a need in `Welcome.swift` if you disagree.

---

## Coding sessions that wait for you

Branch `parked/agent-approvals`.

**What it does.** When a Claude Code or Codex session asks for permission, the closed notch shows a raised hand. Click the session in Agents and its terminal comes forward. You answer there. jpy cannot allow or deny anything: an early version could, and I took that out, because another program on your Mac could have passed your click on to a different command. That version is only in the history, as `b6426c8`. Leave it there.

**Why it waits.** It was tested with made-up messages and temporary folders, never with a real session or a real terminal. It also adds lines to settings files that belong to other tools.

**What could go wrong**

- Your Claude Code or Codex settings file could end up different. jpy writes to it only when you click **Add to file**, and taking the lines out should leave it exactly as it was. Keep your own copy anyway.
- The added lines start a small script in `~/Library/Application Support/jpy/agents` each time the tool does something. A program that may write in your home folder could change that script, as it could change your settings.
- If you delete jpy before removing the lines, they stay. They do nothing, but still start each time.
- A session can say Waiting although you denied the command, until it goes on. Look-alike letters in a project name are not marked.

**How to try it**

1. Copy the two files somewhere safe. One of them may not exist, which is fine:
   ```sh
   cp ~/.claude/settings.json ~/Desktop/claude-settings-before.json
   cp ~/.codex/hooks.json ~/Desktop/codex-hooks-before.json
   ```
2. Follow [Before you try](#before-you-try-any-of-them) with `parked/agent-approvals`.
3. In Settings, open **Agents** and turn on **Follow sessions live**.
4. Open **What would be added** for one tool and read it. Then click **Add to file**. In Codex, type `/hooks` once and trust the lines.
5. Start a new session. Switch to another app and let the session ask for permission. The notch should show a raised hand.
6. Click the session under Recent in Agents. Its terminal should come forward and the hand should go. Answer in the terminal.
7. Quit jpy while a session runs. The session should go on as if nothing happened.
8. **Before you go back**, open jpy again, click **Remove jpy's lines** and turn following off. Then compare:
   ```sh
   diff ~/Desktop/claude-settings-before.json ~/.claude/settings.json
   ```
   No output means the file is exactly as before. Do the same for Codex.

If anything looks wrong, put your copies back. That undoes everything jpy did to those files.

**How to merge it.** An ordinary merge, but `build/v1` has moved on, and eight files conflict today: the README, `COMPONENTS.md`, `AgentsSettings.swift`, `AgentsView.swift`, `AppEraser.swift`, `DataSettings.swift`, `SetupFile.swift` and `InstallTests.swift`. Take care in `AppEraser.swift`: "Erase everything" has to take the lines out of the tools' settings before it deletes jpy's folder. Then run `scripts/test.sh`, which also names any option that is missing from the Settings index or the setup rules.

---

## Moving without the second question

Branch `parked/move-without-asking-again`.

**What it does.** When you open jpy from the disk image, it offers to copy itself to Applications. On this branch it also takes the download mark off the copy. macOS then does not warn a second time, because you already allowed the first one.

**Why it waits.** macOS puts that mark there on purpose, so that it can check an app before it runs. An app that removes its own mark skips the check, which is also what malware does. It saves one confirmation. Having jpy notarized is the better way: that removes the warnings for everyone, without skipping anything.

**What could go wrong**

- People and security tools may rightly distrust an app that does this.
- If the copy in Downloads was changed by someone, macOS gets no second chance to notice.
- To try it, an older jpy in Applications goes to the Trash. It does that only if you agree.

**How to try it**

1. Follow [Before you try](#before-you-try-any-of-them) with `parked/move-without-asking-again`, but instead of the last two lines run:
   ```sh
   DMG=1 VERSION=0.9.0 scripts/package.sh
   ```
2. If jpy is in Applications, rename it to `jpy mine`, so the trial does not touch it.
3. Give the disk image a download mark, as if it came from a browser:
   ```sh
   xattr -w com.apple.quarantine "0081;$(printf %x $(date +%s));Safari;" dist/jpy-0.9.0.dmg
   ```
4. Open the disk image and open jpy inside it. macOS refuses. Allow it in System Settings, **Privacy & Security**, **Open Anyway**. If macOS does not refuse, the mark did not take: upload the image somewhere and download it with a browser instead.
5. jpy offers to move. Click **Move and reopen**. It should open from Applications without another warning. That is all this branch adds.
6. Quit it, put `jpy` from Applications in the Trash, eject the disk image, and give your own jpy its name back.

**How to merge it.** Merging does nothing, because its commits are already in `build/v1` and a later commit took the change back. Undo that later commit instead:

```sh
git switch build/v1
git revert fc974a7
```

The README and the wording in `InstallOffer.swift` conflict today.

---

## Dragging windows

Branch `window-dragging`.

**What it does.** Hold Control and Option and drag anywhere in a window to move it. Right-drag resizes it, and a double-click fills the display. It is off until you turn it on.

**Why it waits.** To do this, jpy has to stand between your mouse and every app. A review found two ways it could get stuck there and leave the Mac unable to take clicks. Fixes for both are written, but few of them have tests, and four older tests on the branch fail.

**What could go wrong**

- **Your clicks stop working in every app.** Hold Escape for two seconds. If that does not help, use the keyboard: ⌘Space, "Terminal", Return, then `killall jpy` and Return. If even that fails, hold the power button.
- A click could arrive twice, or arrive late.
- With a single key such as Command, ordinary double-clicks with that key fill the window instead.

**How to try it**

Only with everything saved, nothing important open, and time for a restart. Do not try it while you share your screen or before a call.

1. Open Terminal, type `killall jpy` and do not press Return yet. Leave that window in front whenever you are not testing.
2. From a second Terminal window, follow [Before you try](#before-you-try-any-of-them) with `window-dragging`. This branch is the oldest, so the copy matters here.
3. Put Windows on a page. In Settings, open **Windows** and turn on **Drag windows from anywhere**. Allow Accessibility when asked.
4. Check the way out first. Hold Escape for two seconds. The option should turn off. If it does not, stop here. Otherwise turn it on again.
5. Hold Control and Option, and drag a window. Let go. Click a few things without the keys. Every click should arrive once.
6. Go through the eight checks at the end of `docs/WINDOW_DRAGGING.md` on that branch. They include turning Accessibility off during a drag, and sleep. That is where it went wrong on paper.
7. Turn the option off before you go back.

**How to merge it.** Not before the four tests pass, the missing ones in `docs/WINDOW_DRAGGING.md` are written, and all eight checks went well. Merging the branch does nothing, because its commit is already in `build/v1` and was taken out again. Undo that instead:

```sh
git switch build/v1
git revert 4f8eec4
```

`WindowsSettings.swift` conflicts today. Its options also need a place in the Settings index and the setup rules. `scripts/test.sh` names the ones that are missing.

---

## When something is merged

Take its section out of this file and its line out of [ROADMAP.md](ROADMAP.md), then delete the branch. Until then, keep a branch easy to pick up by merging `build/v1` into it now and then. That works for `parked/capture` and `parked/agent-approvals`. The other two are only markers for a commit to undo.
