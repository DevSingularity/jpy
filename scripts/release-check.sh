#!/bin/bash
# Checks what a release would contain, from clean clones of the last commit. Changes and publishes nothing.
# Usage: scripts/release-check.sh [--no-tests] [version]     the version comes from the tag on this commit, if there is one
#        WORDS='one|two' also looks for these words in messages, files and the whole history.
set -uo pipefail
cd "$(dirname "$0")/.."
tests=1
[[ "${1:-}" == --no-tests ]] && { tests=; shift; }
tag=$(git describe --tags --exact-match HEAD 2>/dev/null) || tag=
version=${1:-${tag#v}}; version=${version:-0.1.0}

work=$(mktemp -d); volume=
trap '[[ -z "$volume" ]] || hdiutil detach -quiet "$volume"; rm -rf "$work"' EXIT
failures=0
pass() { printf 'ok    %s\n' "$1"; }
fail() { printf 'FAIL  %s\n' "$1"; failures=$((failures + 1)); }
note() { printf 'note  %s\n' "$1"; }
# check <what> <command...>
check() { local what=$1; shift; if "$@" >"$work/said" 2>&1; then pass "$what"; else fail "$what"; tail -5 "$work/said" | cut -c1-300 | sed 's/^/      /'; fi; }
same() { [[ "$1" == "$2" ]] || { echo "expected: $2"; echo "found:    $1"; return 1; }; }

echo "jpy $version at $(git rev-parse --short HEAD)"
[[ -n "$tag" ]] || note "no tag on this commit"
[[ -z "$(git status --porcelain)" ]] || note "changes that are not committed are not checked"

# MARK: Build and tests, in two clones so both run at once

git clone -q --no-local . "$work/package" && git clone -q --no-local . "$work/tests" || exit 1
(cd "$work/package" && VERSION="$version" UNIVERSAL=1 DMG=1 scripts/package.sh) >"$work/package.log" 2>&1 & building=$!
[[ -z "$tests" ]] || { (cd "$work/tests" && scripts/test.sh) >"$work/tests.log" 2>&1 & testing=$!; }

# MARK: The repository and its history

WORDS="${WORDS:-}" /usr/bin/python3 -I scripts/release-history.py || failures=$((failures + $?))
check "no packages from others" bash -c '! grep -nE "\.package\(|\.binaryTarget\(" Package.swift'
check "only pictures of jpy itself are not text" bash -c '! git grep -lI "" | sort | comm -13 - <(git ls-files | sort) | while read -r f; do [ -s "$f" ] && echo "$f"; done | grep -vE "^docs/images/[a-z]+\.jpg$"'
check "MIT licence" grep -q "^MIT License" LICENSE
check "weather data is credited in the README" grep -q "Open-Meteo.com.*CC BY 4.0" README.md
check "release notes" test -s "docs/RELEASE_NOTES_$version.md"

# MARK: What macOS asks

# An answer jpy asks for, and the sentence macOS then needs. Without it macOS ends the app.
needed=$(while read -r call key; do grep -rqE "$call" Sources && echo "$key"; done <<'KEYS' | sort
requestFullAccessToEvents NSCalendarsFullAccessUsageDescription
requestWriteOnlyAccessToEvents NSCalendarsWriteOnlyAccessUsageDescription
requestFullAccessToReminders NSRemindersFullAccessUsageDescription
AVCaptureDevice\.(requestAccess|default)\(.*(\.video|for:.*video) NSCameraUsageDescription
AVCaptureDevice\.requestAccess\(for:.*\.audio|AVAudioEngine\( NSMicrophoneUsageDescription
SFSpeechRecognizer NSSpeechRecognitionUsageDescription
^import.CoreBluetooth|^import.IOBluetooth NSBluetoothAlwaysUsageDescription
^import.CoreLocation NSLocationUsageDescription
^import.Contacts NSContactsUsageDescription
^import.Photos NSPhotoLibraryUsageDescription
NSAppleScript|NSAppleEventDescriptor NSAppleEventsUsageDescription
NWBrowser|NWListener NSLocalNetworkUsageDescription
KEYS
)

# MARK: The app

wait "$building"; built=$?
if [[ $built == 0 ]]; then
  pass "a clean clone builds"
  app="$work/package/dist/jpy.app"; program="$app/Contents/MacOS/jpy"; plist="$app/Contents/Info.plist"
  value() { plutil -extract "$1" raw "$plist"; }
  check "for arm64 and x86_64" same "$(lipo -archs "$program" | tr ' ' '\n' | sort | xargs)" "arm64 x86_64"
  check "for macOS 14 and later" same "$(vtool -show-build "$program" | awk '$1 == "minos" { print $2 }' | sort -u | xargs) $(value LSMinimumSystemVersion)" "14.0 14.0"
  check "version $version" same "$(value CFBundleShortVersionString) $(value CFBundleVersion)" "$version $version"
  check "a sentence for each permission and no other" same "$(plutil -convert json -o - "$plist" | grep -oE 'NS[A-Za-z]+UsageDescription' | sort | xargs)" "$(xargs <<<"$needed")"
  check "an icon" test -s "$app/Contents/Resources/jpy.icns"
  check "signature" codesign --verify --strict --deep "$app"
  if [[ -z "${SIGN_IDENTITY:-}" ]]; then check "signed ad hoc with the hardened runtime" bash -c 'codesign -dv "$1" 2>&1 | grep -q "flags=.*(adhoc,runtime)"' _ "$app"; fi
  for arch in arm64 x86_64; do
    check "entitlements for $arch" same "$(codesign -d --arch "$arch" --entitlements - --xml "$app" 2>/dev/null | plutil -convert json -o - -)" "$(plutil -convert json -o - Support/jpy.entitlements)"
  done
  for arch in arm64 x86_64; do
    if arch "-$arch" /usr/bin/true 2>/dev/null; then
      check "it runs on $arch" bash -c 'mkdir -p "$3" && arch "-$1" "$2" --icon "$3" && [ -s "$3/icon_512x512.png" ]' _ "$arch" "$program" "$work/icon-$arch"
    else note "this Mac cannot run $arch, so that half was only looked at"; fi
  done
  strings -a -n 5 "$program" >"$work/strings"
  check "no local paths in the program" bash -c '! grep -nE "/Users/|/home/|/private/|/var/folders/|\.build/|/DerivedData/" "$1" | grep -v "/Users/sample"' _ "$work/strings"
  check "no debug strings in the program" bash -c '! grep -nE "\b(TODO|FIXME|XXX|DEBUG|debugPrint|localhost|127\.0\.0\.1)\b|[Ll]orem ipsum" "$1"' _ "$work/strings"
  check "no debug symbols in the program" bash -c '! nm -ap "$1" 2>/dev/null | grep -E " (OSO|SO|FUN) " | head -3 | grep .' _ "$program"
  check "weather data is credited in the app" grep -q "Open-Meteo" "$work/strings"

  # MARK: The disk image

  image="$work/package/dist/jpy-$version.dmg"
  check "disk image" hdiutil verify -quiet "$image"
  mkdir "$work/volume"
  if hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$work/volume" "$image"; then
    volume="$work/volume"
    pass "it opens"
    check "it holds jpy, a way to Applications and nothing else" same "$(ls "$volume" | xargs) $(readlink "$volume/Applications")" "Applications jpy.app /Applications"
    check "jpy in it is the same and signed" bash -c 'codesign --verify --strict --deep "$1/jpy.app" && diff -r "$1/jpy.app" "$2"' _ "$volume" "$app"
    note "$(du -h "$image" | awk '{ print $1 }') to download, $(du -sh "$app" | awk '{ print $1 }') installed"
  else fail "it opens"; fi
else fail "a clean clone builds"; tail -15 "$work/package.log" | cut -c1-300; fi

if [[ -n "$tests" ]]; then
  wait "$testing" && pass "tests in a clean clone: $(grep -oE 'Test run with [0-9]+ tests' "$work/tests.log" | awk '{ n += $4 } END { print n }') passed" ||
    { fail "tests in a clean clone"; grep -E "error:|recorded an issue" "$work/tests.log" | cut -c1-300 | head -20; }
fi

echo
[[ $failures == 0 ]] && echo "Nothing found against a release." || echo "$failures to look at before a release."
exit $((failures > 0))
