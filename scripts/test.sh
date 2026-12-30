#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# One run at a time on a Mac, also across worktrees. Side by side they only slow each other down.
# The build comes first, outside the queue. With arguments it cannot know what they mean to a build.
if [[ $# == 0 ]]; then
  swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"}
  set -- --skip-build
fi
lockf -k /tmp/jpy-tests.lock swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
