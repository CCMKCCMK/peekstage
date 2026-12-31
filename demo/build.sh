#!/bin/bash
# Builds the three small programs of the demo into $1.
set -euo pipefail
cd "$(dirname "$0")"; out=$1; mkdir -p "$out"
make_app() { # source, name
  local app=$out/$2.app; rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
  swiftc -O "$1" -o "$app/Contents/MacOS/$2" 2>/dev/null
  /usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string local.demo.$2" -c "Add :CFBundleExecutable string $2" -c "Add :CFBundlePackageType string APPL" -c "Add :CFBundleName string $2" -c "Add :NSHighResolutionCapable bool true" "$app/Contents/Info.plist" >/dev/null
  codesign -f -s - "$app" 2>/dev/null
}
make_app Desk.swift Desk & make_app Shop.swift Shop & swiftc -O hands.swift -o "$out/hands" & wait
