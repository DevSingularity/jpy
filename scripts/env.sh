# Sourced by the other scripts. Command Line Tools ship SDK 27 without the SwiftUI macro
# plugin, so fall back to the newest SDK 26 when Xcode is not the active toolchain.
if [[ "$(xcode-select -p)" == */CommandLineTools ]]; then
  clt=/Library/Developer/CommandLineTools
  sdk=$(ls -d "$clt"/SDKs/MacOSX26.*.sdk 2>/dev/null | sort -V | tail -1)
  [[ -n "$sdk" ]] && export SDKROOT="$sdk"
  TEST_FLAGS=(-Xswiftc -plugin-path -Xswiftc "$clt/usr/lib/swift/host/plugins/testing"
    -Xswiftc -F"$clt/Library/Developer/Frameworks" -Xlinker -F"$clt/Library/Developer/Frameworks"
    -Xlinker -rpath -Xlinker "$clt/Library/Developer/Frameworks" -Xlinker -rpath -Xlinker "$clt/Library/Developer/usr/lib")
else
  TEST_FLAGS=()
fi
