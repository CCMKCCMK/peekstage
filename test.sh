#!/bin/bash
# The logic without a screen: pointer jumps and the place of the stage.
set -euo pipefail
cd "$(dirname "$0")"
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
clang -Os -fobjc-arc -c Sources/Display.m -o "$t/d.o"
swiftc -O -swift-version 5 -import-objc-header Sources/Display.h Sources/Portal.swift Sources/Stage.swift Tests/main.swift "$t/d.o" -o "$t/test"
"$t/test"
