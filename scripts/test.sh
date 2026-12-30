#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# At most three runs at a time on a Mac, also across worktrees. More only slow each other down.
# The build comes first, outside the queue. With arguments it cannot know what they mean to a build.
if [[ $# == 0 ]]; then
  swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"}
  set -- --skip-build
fi
settings() { find ~/Library/Preferences -maxdepth 1 -name 'jpy*' | sort; }
before=$(settings)
lockf -k "/tmp/jpy-tests-$((RANDOM % 3)).lock" swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
# macOS writes settings a moment later.
sleep 2
left=$(comm -13 <(echo "$before") <(settings))
if [[ -n $left ]]; then
  echo "New settings files, from these tests or another run at the same time. Tests use MemoryDefaults, which leaves none:" >&2
  echo "$left" >&2
  # Only there is nothing else running that could have made them.
  [[ -z ${CI:-} ]] || exit 1
fi
