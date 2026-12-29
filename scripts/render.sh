#!/bin/bash
# Renders every screen to evidence/ with sample data.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
swift build
.build/debug/jpy --render "${1:-evidence}"
