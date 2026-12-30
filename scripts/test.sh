#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# At most three test processes at a time on a Mac, also across worktrees. More only slow each other down.
run() { lockf -k "/tmp/jpy-tests-$1.lock" swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "${@:2}"; }
[[ $# == 0 ]] || { run $((RANDOM % 3)) "$@"; exit; }

swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"}
settings() { find ~/Library/Preferences -maxdepth 1 -name 'jpy*' | sort; }
before=$(settings)
# Most tests need the main thread, so a second process halves the time. These lay out whole screens.
screens='Settings|Accessibility|Keyboard|SharedViews|Lifecycle|ClipboardHistory|Standalone'
slot=$((RANDOM % 3))
run $slot --skip-build --filter "$screens" & first=$!
run $(((slot + 1) % 3)) --skip-build --skip "$screens" && rest=0 || rest=$?
wait $first && [[ $rest == 0 ]] || exit 1

# macOS writes settings a moment later.
sleep 2
left=$(comm -13 <(echo "$before") <(settings))
if [[ -n $left ]]; then
  echo "New settings files, from these tests or another run at the same time. Tests use MemoryDefaults, which leaves none:" >&2
  echo "$left" >&2
  # Only there is nothing else running that could have made them.
  [[ -z ${CI:-} ]] || exit 1
fi
