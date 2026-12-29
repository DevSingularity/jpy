#!/bin/bash
# Builds dist/jpy.app. Set UNIVERSAL=1 for arm64 and x86_64 (needs Xcode), DMG=1 for a disk image.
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
sed "s/__VERSION__/$version/g" Support/Info.plist > "$app/Contents/Info.plist"
"$bin/jpy" --icon dist/jpy.iconset
iconutil -c icns dist/jpy.iconset -o "$app/Contents/Resources/jpy.icns"
rm -rf dist/jpy.iconset
codesign --force --options runtime --entitlements Support/jpy.entitlements --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"

if [[ "${DMG:-}" == 1 ]]; then
  stage=$(mktemp -d)
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -volname jpy -srcfolder "$stage" -ov -format UDZO "dist/jpy-$version.dmg"
  rm -rf "$stage"
fi
ls -d dist/*
