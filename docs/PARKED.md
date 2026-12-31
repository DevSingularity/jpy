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

Branch `parked/capture`. The newest version is `w3-capture`, which so far is only on this Mac. It has everything `build/v1` had on 31 December 2026.

**What it does.** Select part of the screen and its text lands on your clipboard, also from a video or a slide. It shows what QR and bar codes say, and takes pictures of an area, a window or the screen. The last ten pictures stay on the tile to copy or drag out. It uses the macOS screenshot tool to select, and reads everything on this Mac. It is on no page until you add it.

**Why it waits.** The tests use drawn pictures and small scripts in place of the screenshot tool. The real selection, the permission and several displays have never been tried.

**What could go wrong**

- **jpy shows up in its own picture.** It hides while you select. Tests prove that it decides to, not that macOS is quick enough.
- **The notch stays away after a picture.** It comes back when the selection ends, when you ask for another one, when the Mac locks, and after two minutes at the latest (10 seconds for the whole screen). If it does not, quit jpy from its menu bar icon and open it again.
- **macOS keeps refusing** although jpy is on in the list, most likely after an update. Remove jpy from the list with the minus button and add it again.
- **A picture holds something private.** The last ten are kept, not encrypted, in `~/Library/Application Support/jpy/captures`. Time Machine leaves them out. Pictures made to read text or a code are deleted at once, or before the next one if jpy crashed.
- **Grabbed text stays in the clipboard history**, as anything you copy does.

**Try it in five minutes**

1. Follow [Before you try](#before-you-try-any-of-them), but write `w3-capture` instead of `origin/parked/capture`. The build takes some minutes, and nobody has to watch it.
2. Press ⌥Space, type "grab text" and press Return. macOS asks for Screen Recording. Allow it in System Settings, and let macOS reopen jpy, or open `dist/jpy.app` again yourself.
3. Do the same again and select some words in a picture. The notch should vanish while you select, come back and show the first words. Paste them somewhere.
4. Press Escape during a selection. Nothing should change, and the last thing you copied should still be there.
5. Type "capture the screen" in Search. Open Capture from Search, right-click the new picture and choose **Open**. jpy should not be in it.
6. Type "read a code" and select a QR code on a web page. The notch should open and show what it says. Nothing should open or be copied by itself.

**If you have more time**

- Take an area and a window, also with the Capture window open. Look for jpy in each picture.
- Click the small timer until it says 3s, then take an area. The notch should count down. Take another one while it counts. It should stop.
- Set a shortcut for **Grab text** in Settings, and use it from another app and from a full screen app.
- With a second display, take the screen while the pointer is on each one. You should get the display with the pointer.
- Turn jpy off in the Screen Recording list while it runs, then grab text. The tile should say what to do.

**How to merge it.** An ordinary merge, without conflicts on 31 December.

```sh
git switch build/v1
git merge w3-capture
scripts/test.sh
```

Then run `scripts/screenshots.sh` for the pictures in the docs, and take **Capture** out of "Not tried by hand yet" in the README. The welcome does not mention Capture, on purpose: asking for Screen Recording in the first minute puts people off. Add it to a need in `Welcome.swift` if you disagree.

---

## Coding sessions that wait for you

Branch `parked/agent-approvals`.

When Claude Code or Codex asks for permission, the closed notch names the project and says **waiting**. A click on the session in Agents brings its terminal forward, and you answer there. jpy only watches and cannot allow or deny anything. It is off until you turn it on.

**Why it waits.** Nobody has tried it with a real session. It adds hooks to the settings of both tools. On copies of real settings files, taking them out again gave back every byte.

**How to try it**

1. Keep a copy of both files. One may not exist, which is fine:
   ```sh
   cp -p ~/.claude/settings.json ~/Desktop/claude-settings-before.json
   cp -p ~/.codex/hooks.json ~/Desktop/codex-hooks-before.json
   ```
2. Follow [Before you try](#before-you-try-any-of-them) with `parked/agent-approvals`.
3. In Settings, **Agents**, turn on **Follow sessions live**. Under Claude Code, read **What would be added**, then click **Add to file**. Sessions that are already open may start using the hooks too. Try Codex another day, the same way, and type `/hooks` there once to trust them.
4. Start a new session, switch to another app and let the session ask for permission. The closed notch should say waiting. Open Agents and click the session: its terminal should come forward.
5. Quit jpy while a session works. The session should go on as if nothing happened.
6. **Before you go back**, open jpy again, click **Remove jpy’s lines** and turn following off. Then compare. No output means the file is as it was:
   ```sh
   diff ~/Desktop/claude-settings-before.json ~/.claude/settings.json
   diff ~/Desktop/codex-hooks-before.json ~/.codex/hooks.json
   ```

If anything looks wrong, copy your files back. If you deleted jpy first, the hooks stay in the settings and do nothing.

**How to merge it.** An ordinary merge. `build/v1` is already in it, up to 30 December. Never bring back `b6426c8` from its history: it could answer for you, and another program could have passed your click on to a different command.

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
