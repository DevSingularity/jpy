#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
swift build --build-tests ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"}
# One run at a time on a Mac, also across worktrees. Side by side they only slow each other down.
lockf -k /tmp/jpy-tests.lock swift test --skip-build ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
