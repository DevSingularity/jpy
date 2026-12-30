#!/bin/bash
# Fails when one of the five waits people notice most has clearly grown, when a letter typed early is lost, or when something is drawn again on every frame. About a minute once built.
# Usage: scripts/speed.sh
#        BUILD=<folder with jpy and JPYKit.o> scripts/speed.sh   checks a build that is there, such as one from before a change
# It counts the instructions of a release build instead of trusting a clock: they stay within two percent on a busy Mac, milliseconds change by half.
# docs/PERFORMANCE.md says what the numbers mean. When one grows for a good reason, raise its limit in the same commit.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

# Millions of instructions on the main thread, for launch on all threads: about a fifth more than on 30 December 2026.
limits='
launch  850  From launch to a notch that answers
open    195  From a click to the open panel
search  240  From the shortcut to Search
keys    500  Typing "report" in Search, 500 apps and 200,000 files
scroll  1250  120 steps through a history of 20,000 copies'

build="${BUILD:-.build/live/release}"
[[ -n "${BUILD:-}" ]] || swift build -c release -Xswiftc -enable-testing --scratch-path .build/live 2>&1 | tail -1
out=$(mktemp -d "${TMPDIR:-/tmp}/jpy-speed.XXXXXX")
# Settings are kept by program name, whatever the home folder is. This one leaves the real ones alone.
own="jpy-speed-$$"
trap 'defaults delete "$own" 2>/dev/null || true; rm -rf "$out" ~/Library/Preferences/"$own.plist"' EXIT
objects=("$build/JPYKit.o"); [[ -f "${objects[0]}" ]] || objects=("$build"/JPYKit.build/*.o)
swiftc -suppress-warnings -swift-version 5 -target "$(uname -m)-apple-macos14.0" -I "$build" -I "$build/Modules" scripts/livecheck/*.swift "${objects[@]}" -o "$out/livecheck"

# As in the app, see LSEnvironment in Support/Info.plist.
export MallocSpaceEfficient=1
live() { mkdir -p "$out/$1/home"; HOME="$out/$1/home" CFFIXED_USER_HOME="$out/$1/home" "$out/livecheck" "$out/$1" "$1" >"$out/$1.txt" 2>&1; }
launch() {
  cp "$build/jpy" "$out/$own"
  for run in 1 2 3 4; do
    home="$out/launch-$run"; mkdir -p "$home/Library/Preferences"
    defaults delete "$own" 2>/dev/null || true
    HOME="$home" CFFIXED_USER_HOME="$home" /usr/bin/time -l "$out/$own" --measure "$home" >"$out/launch-$run.txt" 2>&1
  done
}
# Side by side, because what is counted does not depend on what else is running. Only a virtual Mac has to be timed.
status=0
launch & first=$!
live budgets & second=$!
[[ -z "${CI:-}" ]] || wait $first $second || true
live letters & third=$!
for pid in $first $second $third; do wait "$pid" || status=1; done

# The first launch also fills the caches of macOS, so the best one counts.
rate=$(awk -F' [|] ' '$1 == "rate" { print $2 }' "$out/budgets.txt")
for run in 1 2 3 4; do
  awk -v rate="${rate:-0}" -F'[|]' '/instructions retired/ { split($0, words, " "); counted = words[1] / 1e6 } $1 == "all threads" { timed = $2 * rate }
    END { if (counted > 0) print counted, "counted"; else print timed, "timed" }' "$out/launch-$run.txt"
done | sort -n | awk 'NR == 1 { printf "budget | launch | %.1f | %s\n", $1, $2 }' >>"$out/budgets.txt"

while read -r name limit what; do
  [[ -n "$name" ]] || continue
  awk -F' [|] ' -v name="$name" -v limit="$limit" -v what="$what" '
    $1 == "budget" && $2 == name {
      found = 1
      # A clock is less exact, even beside work whose size is known. On GitHub scrolling took twice the limit, the rest far less.
      if ($4 == "timed") limit *= 2.5
      late = $3 > limit
      printf "  %s  %-58s %6.0f of %.0f\n", late ? "FAIL" : "ok  ", what, $3, limit
    }
    END { if (!found) printf "  FAIL  %-58s was not measured\n", what; exit !found || late }' "$out/budgets.txt" || status=1
done <<<"$limits"
grep -h "FAIL\|STOP\|fatal\|error" "$out/budgets.txt" "$out/letters.txt" || true
grep "  ok" "$out/letters.txt" || true
exit $status
