#!/bin/bash
# Times a release launch, its memory and its size: scripts/measure.sh [runs]. Uses an empty home folder and settings of its own, and shows nothing on screen.
# The best run is printed, because other apps only ever make it slower.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
[[ -n "${SKIP_BUILD:-}" ]] || swift build -c release
jpy="$PWD/.build/release/jpy"
# Without this option the app would really start.
grep -q "Run scripts/measure.sh" "$jpy" || { echo "This build cannot measure itself. Build it again." >&2; exit 1; }

# macOS keeps settings by program name, whatever the home folder is. A name of its own starts without any and leaves the real ones alone.
own="jpy-measure-$$"
trap 'defaults delete "$own" 2>/dev/null || true; rm -rf "$copy" ~/Library/Preferences/"$own.plist"' EXIT
copy="$(mktemp -d)"
cp "$jpy" "$copy/$own"

# measure <name> [defaults arguments]
measure() {
  local name="$1" results home
  shift
  results="$(mktemp -d)"
  for ((run = 0; run < runs; run++)); do
    home="$(mktemp -d)"
    mkdir -p "$home/Library/Preferences"
    defaults delete "$own" 2>/dev/null || true
    MallocSpaceEfficient=1 CFFIXED_USER_HOME="$home" HOME="$home" "$copy/$own" --measure "$home" "$@" >"$results/$run"
    rm -rf "$home"
  done
  echo "$name"
  awk -F'|' '
    !($1 in order) { order[$1] = ++count; name[count] = $1; wall[$1] = $2; work[$1] = $3; next }
    { if ($2 + 0 < wall[$1] + 0) wall[$1] = $2; if ($3 + 0 < work[$1] + 0) work[$1] = $3 }
    END { for (i = 1; i <= count; i++) printf "  %-32s %8s %8s\n", name[i], wall[name[i]], work[name[i]] }' "$results"/*
  rm -rf "$results"
}

runs="${1:-10}"
echo "                                 since start  main thread work, in ms"
measure "Default pages"
# One page always stays, and an idle Timer does nothing.
nothing='{"pages":[{"id":"00000000-0000-0000-0000-000000000000","left":"timer"}],"pinned":[],"compactOrder":[],"clipboardShortcut":null}'
measure "Nothing on" -preferences "<$(printf %s "$nothing" | xxd -p | tr -d '\n')>"

# As in the app, for one kind of processor.
strip -rSTx "$jpy" -o "$copy/stripped" 2>/dev/null
size=$(($(stat -f %z "$copy/stripped") / 1000)) most=13500
echo "Program                              $size KB"
((size <= most)) || { echo "The program may take $most KB. What grew is in: swift demangle < <(nm -n $jpy)" >&2; exit 1; }
