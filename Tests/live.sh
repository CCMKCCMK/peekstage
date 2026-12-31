#!/bin/bash
# With a real screen: does anything of an app on the stage ever show up on the main display,
# and does it get the front? Compares a plain start with `peekstage open`. Takes 30 seconds.
set -euo pipefail
cd "$(dirname "$0")/.."
P="${PEEKSTAGE:-build/PeekStage.app/Contents/Resources/peekstage}"
t=$(mktemp -d); app=$t/Pushy.app; trap 'pkill -x Pushy || true; rm -rf "$t"' EXIT
mkdir -p $app/Contents/MacOS
swiftc -O Tests/Pushy/main.swift -o $app/Contents/MacOS/Pushy & swiftc -O Tests/watch.swift -o $t/watch & wait
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string local.pushy" -c "Add :CFBundleExecutable string Pushy" -c "Add :CFBundlePackageType string APPL" -c "Add :CFBundleName string Pushy" $app/Contents/Info.plist >/dev/null
codesign -f -s - $app 2>/dev/null
echo "started plainly:"; $t/watch Pushy 6 & sleep 1; open $app; wait $!; pkill -x Pushy; sleep 1
echo "started with peekstage open:"; $t/watch Pushy 7 & w=$!; sleep 1; $P open $app; wait $w; $P status
echo "started again by itself:"; pkill -x Pushy; sleep 1; $t/watch Pushy 6 & w=$!; sleep 1; open $app; wait $w; $P status
echo "sent back after it has quit, then started (belongs on the real screen again):"; pkill -x Pushy; sleep 1; $P back; $t/watch Pushy 5 & w=$!; sleep 1; open $app; wait $w; $P status
