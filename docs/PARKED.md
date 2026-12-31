# Parked work

Two things are built but not in jpy. Each waits on a branch of its own, because it can only be proven on a real Mac, or because it carries a risk that needs a decision first.

| Branch | What it does | Why it waits | Risk of trying it |
|---|---|---|---|
| [`parked/move-without-asking-again`](#moving-without-the-second-question) | Spares people a second macOS warning after installing | It skips a security question of macOS | Low to try, but a decision to ship |
| [`window-dragging`](#dragging-windows) | Moves a window by holding keys | It can block your clicks, and the fixes are barely tested | High |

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
   git worktree add --detach ../jpy-try origin/parked/move-without-asking-again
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

Take its section out of this file and its line out of [ROADMAP.md](ROADMAP.md), then delete the branch. Both branches are only markers for a commit to undo.
