#!/bin/bash
# Builds dist/jpy.app. Set UNIVERSAL=1 for arm64 and x86_64, DMG=1 for a disk image.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
version=${VERSION:-0.1.0}
arch=()
[[ "${UNIVERSAL:-}" == 1 ]] && arch=(--arch arm64 --arch x86_64)
swift build -c release ${arch[@]+"${arch[@]}"}
bin=$(swift build -c release ${arch[@]+"${arch[@]}"} --show-bin-path)

app=dist/jpy.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist/jpy.iconset
cp "$bin/jpy" "$app/Contents/MacOS/jpy"
# Names are more than half of the file, and only a debugger reads them. Kept beside the app, they make a crash report readable:
# unzip them and run  atos -o jpy.dSYM/Contents/Resources/DWARF/jpy -arch arm64 -l <load address> <address>
ditto -c -k --keepParent "$bin/jpy.dSYM" "dist/jpy-$version-symbols.zip"
strip -rSTx "$app/Contents/MacOS/jpy"
sed "s/__VERSION__/$version/g" Support/Info.plist > "$app/Contents/Info.plist"
"$bin/jpy" --icon dist/jpy.iconset
iconutil -c icns dist/jpy.iconset -o "$app/Contents/Resources/jpy.icns"
rm -rf dist/jpy.iconset
# With a certificate, also one made at home, macOS keeps Accessibility from build to build. Without one, each build is a new app to it.
# The first time macOS asks whether codesign may use the key: Always Allow.
certificate="jpy Code Signing"
security find-certificate -c "$certificate" >/dev/null 2>&1 || certificate=-
codesign --force --options runtime --entitlements Support/jpy.entitlements --sign "${SIGN_IDENTITY:-$certificate}" "$app"
codesign --verify --strict "$app"

if [[ "${DMG:-}" == 1 ]]; then
  work=$(mktemp -d)
  volume=
  trap '[[ -z "$volume" ]] || hdiutil detach -quiet "$volume" || true; rm -rf "$work"' EXIT
  mkdir -p "$work/stage/.background"
  cp -R "$app" "$work/stage/"
  ln -s /Applications "$work/stage/Applications"
  "$bin/jpy" --disk-image "$work"
  tiffutil -cathidpicheck "$work/background-1.png" "$work/background-2.png" -out "$work/stage/.background/background.tiff"
  # The window layout names the files by their number on the disk, so it is written once they are there.
  hdiutil create -quiet -volname jpy -fs HFS+ -srcfolder "$work/stage" -format UDRW "$work/jpy.dmg"
  mkdir "$work/jpy"
  hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$work/jpy" "$work/jpy.dmg"
  volume="$work/jpy"
  /usr/bin/python3 -I scripts/disk-image-window.py "$volume"
  rm -rf "$volume/.fseventsd"
  hdiutil detach -quiet "$volume"
  volume=
  hdiutil convert -quiet "$work/jpy.dmg" -format ULMO -ov -o "dist/jpy-$version.dmg"
fi
ls -d dist/*
