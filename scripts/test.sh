#!/bin/bash
# Usage: scripts/test.sh [swift test arguments]
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
swift test ${TEST_FLAGS[@]+"${TEST_FLAGS[@]}"} "$@"
