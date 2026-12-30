#!/bin/bash
# Drives the real notch, component windows and Search without a person, far outside every display. Not part of the tests.
# Usage: scripts/livecheck.sh            what it does, about 100 seconds
#        scripts/livecheck.sh --measure  processor, memory and opening, in a release build
#        scripts/livecheck.sh --keys     what each key costs in Search and the clipboard, in a release build
#        scripts/livecheck.sh --speed    every frame of opening, closing and turning pages, and long lists, in a release build
# Keyboard checks run only while the screen is locked or on GitHub, when no typing can be taken from you.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
out=$(mktemp -d "${TMPDIR:-/tmp}/jpy-livecheck.XXXXXX")
trap 'pkill -f "$out/livecheck" || true' EXIT
modes=(behave windows search letters); build=.build/debug
if [[ "${1:-}" == --measure || "${1:-}" == --keys || "${1:-}" == --speed ]]; then
  modes=(nothing clocks timer open system rounds memory)
  if [[ "$1" == --keys ]]; then modes=(keys); elif [[ "$1" == --speed ]]; then modes=(speed-notch speed-motion speed-views speed-search); fi
  build=.build/live/release
  swift build -c release -Xswiftc -enable-testing --scratch-path .build/live 2>&1 | tail -1
else
  swift build 2>&1 | tail -1
fi
# One file for the whole module, or with Xcode 26 and older one for each source.
objects=("$build/JPYKit.o"); [[ -f "${objects[0]}" ]] || objects=("$build"/JPYKit.build/*.o)
swiftc -suppress-warnings -swift-version 5 -target "$(uname -m)-apple-macos14.0" -I "$build" -I "$build/Modules" scripts/livecheck/*.swift "${objects[@]}" -o "$out/livecheck"
# In a home of its own, so nothing real can be read or written.
run() { mkdir -p "$out/$1/home"; HOME="$out/$1/home" CFFIXED_USER_HOME="$out/$1/home" "$out/livecheck" "$out/$1" "$1"; }
pids=(); status=0
# Alone, because the others would slow it down.
if [[ "${1:-}" == --measure ]]; then
  for _ in 1 2 3; do run launch || status=$?; done
  run opening || status=$?
fi
for mode in "${modes[@]}"; do
  run "$mode" & pids+=($!)
  # A shared machine has too few processors for more than one.
  [[ -z "${CI:-}" ]] || wait $! || true
done
for pid in "${pids[@]}"; do wait "$pid" || status=$?; done
# A process each, because it ends with it.
if [[ $# == 0 ]]; then
  pids=()
  for state in closed opening open closing search clipboard typing windows script settings sheet welcome alert timer; do
    run "quit-$state" & pids+=($!)
    [[ -z "${CI:-}" ]] || wait $! || true
  done
  for pid in "${pids[@]}"; do wait "$pid" || { status=$?; echo "  FAIL  a quit check ended with $status"; }; done
fi
echo "Pictures: $out"
exit $status
