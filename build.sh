#!/bin/bash
# Builds PeekStage.app into build/. Needs only the Xcode command line tools.
# It is signed with a certificate made on this Mac once, so that macOS keeps the
# two permissions after an update.
set -euo pipefail
cd "$(dirname "$0")"
app=build/PeekStage.app
rm -rf build; mkdir -p $app/Contents/{MacOS,Resources}
clang -Os -fobjc-arc -mmacosx-version-min=14.0 -c Sources/Display.m -o build/Display.o
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -import-objc-header Sources/Display.h Sources/*.swift build/Display.o -o $app/Contents/MacOS/PeekStage
printf '#!/bin/sh\nexec "$(dirname "$(readlink "$0" || echo "$0")")/../MacOS/PeekStage" cli "$@"\n' > $app/Contents/Resources/peekstage
chmod +x $app/Contents/Resources/peekstage
cat > $app/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.peekstage</string>
<key>CFBundleName</key><string>PeekStage</string>
<key>CFBundleExecutable</key><string>PeekStage</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$(cat VERSION)</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P

home="$HOME/Library/Application Support/PeekStage/signing"
keys="$home/signing.keychain-db"
name="PeekStage local signing"
if [[ ! -f $keys ]]; then
  mkdir -p "$home"; chmod 700 "$home"
  t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
  (umask 077; openssl rand -hex 24 > "$home/password")
  pass=$(<"$home/password")
  printf '[req]\ndistinguished_name=n\nx509_extensions=e\nprompt=no\n[n]\nCN=%s\n[e]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$name" > "$t/c"
  openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$t/c" -keyout "$t/k" -out "$t/crt" 2>/dev/null
  openssl pkcs12 -export -inkey "$t/k" -in "$t/crt" -out "$t/p12" -passout "pass:$pass"
  security create-keychain -p "$pass" "$keys"
  security import "$t/p12" -f pkcs12 -k "$keys" -P "$pass" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$keys" >/dev/null
fi
security unlock-keychain -p "$(<"$home/password")" "$keys"
id=$(security find-certificate -c "$name" -Z "$keys" | awk '/SHA-1/{print $NF}')
codesign -f -s "$id" --keychain "$keys" $app 2>/dev/null
codesign --verify $app
rm build/Display.o
echo "built $app ($(du -sh $app | cut -f1 | tr -d ' '))"
