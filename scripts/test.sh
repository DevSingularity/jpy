#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# At most three test processes at a time on a Mac, also across worktrees. More only slow each other down.
run() { lockf -k "/tmp/jpy-tests-$1.lock" swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "${@:2}"; }
[[ $# == 0 ]] || { run $((RANDOM % 3)) "$@"; exit; }

swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"}
# Most tests need the main thread, so a second process halves the time. These lay out whole screens.
screens='Settings|Accessibility|Keyboard|SharedViews|Lifecycle|ClipboardHistory|Standalone'
slot=$((RANDOM % 3))
run $slot --skip-build --filter "$screens" & first=$!
run $(((slot + 1) % 3)) --skip-build --skip "$screens" && rest=0 || rest=$?
wait $first && exit $rest
