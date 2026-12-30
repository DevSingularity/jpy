#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
# One run at a time on a Mac, also across worktrees. Side by side they only slow each other down.
# The build comes first, outside the queue. With arguments it cannot know what they mean to a build.
[[ $# == 0 ]] && swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} && set -- --skip-build
lockf -k "/tmp/jpy-tests-$((RANDOM % 3)).lock" swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
