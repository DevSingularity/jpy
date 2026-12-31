#!/bin/bash
# Makes the pictures in docs/images from the app's own renderer and sample data. Nothing on your screen is captured.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh

scenes="$(mktemp -d)"
trap 'rm -rf "$scenes"' EXIT

swift build
# Only the scenes used below.
solo=(calendar weather timer shelf agents system mirror tasks notes clocks tools windows prompter devices countdown pulls script capture)
export JPY_SCENES="page-1 closed-two hud-volume quick clipboard window-clocks ${solo[*]/#/solo-}"
# A fixed place and language, so a second run gives the same pictures. Only the clipboard sample follows today's date.
TZ=America/Los_Angeles .build/debug/jpy --render "$scenes" -AppleLocale en_US -AppleLanguages "(en)"

mkdir -p docs/images

# picture <scene> <name> <width> <height>: keeps the top middle of a scene, in pixels.
picture() {
  local full
  full="$(sips -g pixelWidth "$scenes/$1.png" | awk '/pixelWidth/ { print $2 }')"
  # An offset of 0 means "centred" to sips, so the crop starts one pixel down.
  sips -c "$4" "$3" --cropOffset 1 "$(((full - $3) / 2))" -s format jpeg -s formatOptions 90 \
    "$scenes/$1.png" --out "docs/images/$2.jpg" >/dev/null
}

picture page-1 open 1520 476
picture closed-two closed 1000 112
picture hud-volume alert 1000 112
picture quick search 1400 864
picture window-clocks window 1360 540
for component in "${solo[@]}"; do
  picture "solo-$component" "$component" 1520 476
done
picture clipboard clipboard 1400 864

du -ch docs/images/*.jpg | tail -1
